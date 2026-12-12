require 'caxlsx'

module RedmineCapacity
  # Builds the workbook in the layout of the capacity template:
  #   "Danh mục"  : lists used by the dropdowns
  #   "Capacity"  : person x item x week allocation (template sheet "Capa_PTUD")
  #   "Projects"  : item x week status and schedule health (template sheet "Projects")
  class XlsxExporter
    FIXED_HEADERS = %w[name role department division id item].freeze
    FIRST_DATA_ROW = 7
    FIRST_WEEK_COL = 7 # column G on the Capacity sheet
    PROJ_FIRST_ROW = 6
    PROJ_FIRST_WEEK_COL = 5 # 0-based index of column F on the Projects sheet
    SPARE_ROWS = 100 # rows below the data that still get dropdowns
    DEFAULT_DIVISIONS = ['Phát triển Ngân hàng lõi', 'Phát triển Ứng dụng tích hợp',
                         'Phát triển Ngân hàng số', 'Phát triển Ứng dụng nội bộ'].freeze

    Row = Struct.new(:user, :role, :department, :division, :code, :title, :weeks, :project_id, :issue_id)

    # group: :project (one row per person x project) or :issue (per person x issue)
    def initialize(calculator, project_ids, group: :project, today: Date.today, role: nil, project: nil)
      @role = role.presence
      @project = project
      @calc = calculator
      @project_ids = project_ids
      @group = group.to_sym == :issue ? :issue : :project
      @today = today
    end

    def self.week_label(date)
      format('W%02d/%d', date.day, date.month)
    end

    def self.divisions
      list = Setting.plugin_redmine_capacity['divisions'].to_s.lines.map(&:strip).reject(&:empty?)
      list.empty? ? DEFAULT_DIVISIONS : list
    end

    def rows
      @rows ||= build_rows
    end

    def to_xlsx
      pkg = Axlsx::Package.new
      wb = pkg.workbook
      st = styles(wb)
      wb.add_worksheet(name: 'Danh mục') { |ws| write_catalog(ws, st) }
      wb.add_worksheet(name: 'Capacity') do |ws|
        write_header(ws, st)
        rows.each { |r| write_row(ws, r, st) }
        finish(ws, st)
      end
      wb.add_worksheet(name: 'Projects') { |ws| write_projects(ws, st) }
      wb.add_worksheet(name: I18n.t(:label_load_sheet)) { |ws| write_team_load(ws, st) } if @project
      pkg.to_stream.read
    end

    private

    # ---------- data ----------

    def build_rows
      users = User.where(id: @calc.entries.map(&:user_id).uniq).index_by(&:id)
      projects = Project.where(id: @calc.entries.map(&:project_id).uniq).index_by(&:id)
      issues = Issue.where(id: @calc.entries.map(&:issue_id).compact.uniq).index_by(&:id)
      roles = member_roles
      cfs = user_custom_fields

      grouped = @calc.entries.group_by do |e|
        @group == :issue && e.issue_id ? [e.user_id, :issue, e.issue_id] : [e.user_id, :project, e.project_id]
      end
      out = grouped.map do |(uid, kind, id), es|
        user = users[uid]
        next unless user
        project = projects[es.first.project_id]
        issue = kind == :issue ? issues[id] : nil
        weeks = es.group_by(&:week_start).transform_values { |l| l.sum(&:percent).round(1) }
        Row.new(user.name, roles[[uid, project.id]].to_s,
                custom_value(user, cfs[:department]), custom_value(user, cfs[:division]),
                project.identifier,
                issue ? "##{issue.id} #{issue.subject}" : project.name, weeks,
                project.id, issue&.id)
      end.compact
      out = out.select { |r| r.role.to_s.split(', ').include?(@role) } if @role
      out.sort_by { |r| [r.user.to_s.downcase, r.title.to_s.downcase] }
    end

    # One entry per distinct item (ID + name) found on the Capacity sheet.
    def project_items
      rows.group_by { |r| [r.project_id, r.issue_id] }.map do |(pid, iid), rs|
        owner = rs.map(&:division).reject(&:blank?).tally.max_by(&:last)&.first.to_s
        { project_id: pid, issue_id: iid, code: rs.first.code, title: rs.first.title, owner: owner }
      end.sort_by { |i| [i[:code].to_s.downcase, i[:title].to_s.downcase] }
    end

    def member_roles
      Member.where(project_id: @project_ids).includes(:roles).each_with_object({}) do |m, h|
        h[[m.user_id, m.project_id]] = m.roles.map(&:name).join(', ')
      end
    end

    def user_custom_fields
      all = UserCustomField.all.to_a
      find = ->(*names) { all.find { |c| names.include?(c.name.to_s.downcase) } }
      { department: find.call('phòng', 'phong', 'department'),
        division: find.call('bộ phận', 'bo phan', 'division') }
    end

    def custom_value(user, cf)
      cf ? user.custom_field_value(cf).to_s : ''
    end

    # ---------- styles ----------

    def styles(wb)
      s = wb.styles
      border = { style: :thin, color: '000000' }
      {
        title: s.add_style(bg_color: 'FF0000', alignment: { horizontal: :center }, sz: 10),
        head: s.add_style(b: true, alignment: { horizontal: :center, vertical: :center, wrap_text: true },
                          border: border, bg_color: 'D9E1F2'),
        label: s.add_style(alignment: { horizontal: :center }, border: border, bg_color: 'F2F2F2'),
        sub: s.add_style(num_fmt: 9, alignment: { horizontal: :right }, border: border, b: true),
        text: s.add_style(border: border),
        grey: s.add_style(border: border, bg_color: 'EDEDED'),
        center: s.add_style(border: border, alignment: { horizontal: :center }),
        pct: s.add_style(num_fmt: 9, alignment: { horizontal: :right }, border: border),
        over: s.add_style(bg_color: 'FFC7CE', fg_color: '9C0006', type: :dxf),
        ok: s.add_style(bg_color: '28A745', fg_color: 'FFFFFF', type: :dxf),
        late: s.add_style(bg_color: 'DC3545', fg_color: 'FFFFFF', type: :dxf),
        risk: s.add_style(bg_color: 'FFC107', fg_color: '000000', type: :dxf),
        early: s.add_style(bg_color: '0054A6', fg_color: 'FFFFFF', type: :dxf),
        done: s.add_style(bg_color: 'C6EFCE', type: :dxf),
        h1: s.add_style(bg_color: 'DCFCE7', fg_color: '166534', type: :dxf),
        h2: s.add_style(bg_color: '86EFAC', fg_color: '14532D', type: :dxf),
        h3: s.add_style(bg_color: 'FDE68A', fg_color: '78350F', type: :dxf),
        h4: s.add_style(bg_color: 'F87171', fg_color: 'FFFFFF', type: :dxf),
        group: s.add_style(b: true, bg_color: 'E2E8F0', border: border),
        group_pct: s.add_style(b: true, bg_color: 'E2E8F0', border: border, num_fmt: 9, alignment: { horizontal: :right })
      }
    end

    def weeks
      @calc.weeks
    end

    def last_col_idx
      FIRST_WEEK_COL - 1 + weeks.size
    end

    def col(idx0)
      Axlsx.col_ref(idx0)
    end

    # ---------- sheet "Danh mục" ----------

    def catalog_ranges
      divs = self.class.divisions
      {
        divisions: "'Danh mục'!$A$3:$A$#{2 + divs.size}",
        states: "'Danh mục'!$C$3:$C$#{2 + ItemStatus::STATES.size}",
        progress: "'Danh mục'!$E$3:$E$#{2 + ItemStatus::PROGRESS.size}"
      }
    end

    def write_catalog(ws, st)
      divs = self.class.divisions
      states = ItemStatus::STATES
      prog = ItemStatus::PROGRESS
      ws.add_row([nil], style: st[:text]) # row 1
      ws.add_row([I18n.t(:label_export_division), nil, I18n.t(:label_export_status), nil,
                  I18n.t(:label_export_progress)], style: st[:head])
      [divs.size, states.size, prog.size].max.times do |i|
        ws.add_row([divs[i], nil, states[i], nil, prog[i]], style: st[:text])
      end
      ws.column_widths 32, 3, 24, 3, 18
    end

    # ---------- sheet "Capacity" ----------

    def write_header(ws, st)
      blank = Array.new(last_col_idx)
      ws.add_row(blank.dup) # row 1
      ws.add_row(blank.dup.tap do |r|
        r[1] = I18n.t(:label_export_guide)
        r[3] = I18n.t(:label_export_guide_text)
      end, style: st[:text]) # row 2
      ws.add_row(Array.new(FIRST_WEEK_COL - 1) + weeks.map { |w| self.class.week_label(w) }, style: st[:label]) # row 3
      ws.add_row(FIXED_HEADERS.map { |k| I18n.t("label_export_#{k}") } +
                 [I18n.t(:label_export_weekly_share)] + Array.new(weeks.size - 1), style: st[:head]) # row 4
      ws.add_row(Array.new(FIRST_WEEK_COL - 1) + weeks.map { |w| self.class.week_label(w) }, style: st[:head]) # row 5
      last_row = [FIRST_DATA_ROW + rows.size - 1, FIRST_DATA_ROW].max
      ws.add_row(Array.new(FIRST_WEEK_COL - 1) + weeks.each_index.map { |i|
        c = col(FIRST_WEEK_COL - 1 + i)
        "=SUBTOTAL(9,#{c}#{FIRST_DATA_ROW}:#{c}#{last_row})"
      }, style: st[:sub]) # row 6

      ws.merge_cells('B2:C2')
      ws.merge_cells('D2:F2')
      ws.merge_cells("G4:#{col(last_col_idx - 1)}4") if weeks.size > 1
      %w[A B C D E F].each { |c| ws.merge_cells("#{c}4:#{c}5") }
      ws.rows[1].cells[1].style = st[:title]
    end

    def write_row(ws, r, st)
      vals = [r.user, r.role, r.department, r.division, r.code, r.title] +
             weeks.map { |w| (v = r.weeks[w]) && v > 0 ? (v / 100.0).round(3) : nil }
      ws.add_row(vals, style: Array.new(FIRST_WEEK_COL - 1, st[:text]) + Array.new(weeks.size, st[:pct]))
    end

    def finish(ws, st)
      last = [FIRST_DATA_ROW + rows.size - 1, FIRST_DATA_ROW].max
      ws.auto_filter = "A4:D#{last}" if rows.any?
      freeze(ws, 'A4', 3)
      ws.column_widths(*([22, 10, 10, 28, 20, 60] + Array.new(weeks.size, 8)))
      ws.add_data_validation("D#{FIRST_DATA_ROW}:D#{last + SPARE_ROWS}",
        type: :list, formula1: catalog_ranges[:divisions], allowBlank: true,
        showErrorMessage: true, errorTitle: I18n.t(:label_export_division),
        error: I18n.t(:label_export_invalid_list), showInputMessage: true,
        promptTitle: I18n.t(:label_export_division), prompt: I18n.t(:label_export_pick_list))
      ws.add_conditional_formatting("#{col(FIRST_WEEK_COL - 1)}6:#{col(last_col_idx - 1)}6",
        type: :cellIs, operator: :greaterThan, formula: '1', dxfId: st[:over], priority: 1)
    end

    def freeze(ws, top_left, y_split)
      ws.sheet_view.pane do |p|
        p.top_left_cell = top_left
        p.state = :frozen
        p.y_split = y_split
        p.x_split = 0
        p.active_pane = :bottom_left
      end
    end

    # ---------- sheet "Projects" ----------

    def write_projects(ws, st)
      items = project_items
      statuses = ItemStatus.new(today: @today)
      n = weeks.size
      note_idx = PROJ_FIRST_WEEK_COL + n          # 0-based index of "Ghi chú"
      blank = Array.new(note_idx + 1)
      labels = weeks.map { |w| self.class.week_label(w) }

      ws.add_row(blank.dup)
      ws.add_row(blank.dup.tap do |r|
        r[1] = I18n.t(:label_export_guide)
        r[2] = I18n.t(:label_export_projects_grey)
        r[3] = I18n.t(:label_export_projects_leader)
      end, style: st[:text])
      ws.add_row(Array.new(PROJ_FIRST_WEEK_COL) + labels, style: st[:label])
      ws.add_row([I18n.t(:label_export_stt), I18n.t(:label_export_id), I18n.t(:label_export_item),
                  I18n.t(:label_export_owner), I18n.t(:label_export_progress), I18n.t(:label_export_status)] +
                 Array.new(n - 1) + [I18n.t(:label_export_note)], style: st[:head])
      ws.add_row(Array.new(PROJ_FIRST_WEEK_COL) + labels, style: st[:head])

      items.each_with_index do |it, idx|
        states = statuses.weekly_states(it[:project_id], it[:issue_id], weeks)
        ws.add_row([idx + 1, it[:code], it[:title], it[:owner], statuses.progress(it[:project_id], it[:issue_id])] +
                   weeks.map { |w| states[w].presence } + [nil],
                   style: [st[:grey], st[:text], st[:text], st[:grey], st[:center]] +
                          Array.new(n, st[:center]) + [st[:text]])
      end

      ws.merge_cells('D2:G2')
      %w[A B C D E].each { |c| ws.merge_cells("#{c}4:#{c}5") }
      ws.merge_cells("#{col(PROJ_FIRST_WEEK_COL)}4:#{col(note_idx - 1)}4") if n > 1
      ws.merge_cells("#{col(note_idx)}4:#{col(note_idx)}5")
      ws.rows[1].cells[1].style = st[:title]

      last = [PROJ_FIRST_ROW + items.size - 1, PROJ_FIRST_ROW].max
      ws.auto_filter = "A4:#{col(note_idx)}#{last}" if items.any?
      ws.sheet_view.pane do |p|
        p.top_left_cell = 'D6'
        p.state = :frozen
        p.x_split = 3
        p.y_split = 5
        p.active_pane = :bottom_right
      end
      ws.column_widths(*([6, 22, 60, 28, 16] + Array.new(n, 18) + [30]))

      f = col(PROJ_FIRST_WEEK_COL)
      l = col(note_idx - 1)
      ws.add_data_validation("E#{PROJ_FIRST_ROW}:E#{last + SPARE_ROWS}",
        type: :list, formula1: catalog_ranges[:progress], allowBlank: true, showErrorMessage: true,
        errorTitle: I18n.t(:label_export_progress), error: I18n.t(:label_export_invalid_list))
      ws.add_data_validation("#{f}#{PROJ_FIRST_ROW}:#{l}#{last + SPARE_ROWS}",
        type: :list, formula1: catalog_ranges[:states], allowBlank: true, showErrorMessage: true,
        errorTitle: I18n.t(:label_export_status), error: I18n.t(:label_export_invalid_list))

      range_e = "E#{PROJ_FIRST_ROW}:E#{last + SPARE_ROWS}"
      { 'Đúng tiến độ' => :ok, 'Trễ tiến độ' => :late, 'Nguy cơ' => :risk, 'Sớm tiến độ' => :early }
        .each_with_index do |(name, key), i|
        ws.add_conditional_formatting(range_e, type: :expression, formula: "$E#{PROJ_FIRST_ROW}=\"#{name}\"",
                                               dxfId: st[key], priority: 1 + i)
      end
      ws.add_conditional_formatting("#{f}#{PROJ_FIRST_ROW}:#{l}#{last + SPARE_ROWS}", type: :expression,
        formula: "IFERROR(LOOKUP(2,1/($#{f}#{PROJ_FIRST_ROW}:#{f}#{PROJ_FIRST_ROW}<>\"\"),$#{f}#{PROJ_FIRST_ROW}:#{f}#{PROJ_FIRST_ROW})=\"Hoàn thành\",FALSE)",
        dxfId: st[:done], priority: 5)
    end

    # ---------- sheet "Team load" (same numbers as the Gantt+ heatmap) ----------

    def write_team_load(ws, st)
      heat = LoadHeatmap.new(@project, calculator: @calc, role: @role)
      ws.add_row([I18n.t(:label_load_heatmap)], style: st[:group])
      ws.add_row([I18n.t(:label_export_name)] + heat.weeks.map { |w| self.class.week_label(w) }, style: st[:head])
      rows = 0
      heat.groups.each do |role_name, members|
        avgs = heat.weeks.map { |w| (v = heat.average(members, w)) > 0 ? (v / 100.0).round(3) : nil }
        ws.add_row(["#{role_name} (#{members.size})"] + avgs,
                   style: [st[:group]] + Array.new(heat.weeks.size, st[:group_pct]))
        rows += 1
        members.each do |u|
          vals = heat.weeks.map { |w| (v = heat.cell(u, w).percent) > 0 ? (v / 100.0).round(3) : nil }
          ws.add_row([u.name] + vals, style: [st[:text]] + Array.new(heat.weeks.size, st[:pct]))
          rows += 1
        end
      end
      ws.column_widths(*([28] + Array.new(heat.weeks.size, 8)))
      return if rows.zero?

      first = col(1)
      last = col(heat.weeks.size)
      top = "#{first}3"
      range = "#{first}3:#{last}#{2 + rows}"
      [[:h4, "#{top}>1"], [:h3, "AND(#{top}>=0.8,#{top}<=1)"], [:h2, "AND(#{top}>=0.5,#{top}<0.8)"],
       [:h1, "AND(#{top}>0,#{top}<0.5)"]].each_with_index do |(key, formula), i|
        ws.add_conditional_formatting(range, type: :expression, formula: formula, dxfId: st[key], priority: 1 + i)
      end
      ws.sheet_view.pane do |p|
        p.top_left_cell = 'B3'
        p.state = :frozen
        p.x_split = 1
        p.y_split = 2
        p.active_pane = :bottom_right
      end
    end
  end
end
