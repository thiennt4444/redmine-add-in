require 'caxlsx'

module RedmineCapacity
  # Builds the weekly capacity workbook in the layout of the "Capa_PTUD" template:
  #   rows 2-5 header block, row 6 SUBTOTAL per week, data from row 7,
  #   one row per person x item, weeks as columns (value = fraction, shown as %).
  class XlsxExporter
    FIXED_HEADERS = %w[name role department division id item].freeze
    FIRST_DATA_ROW = 7
    FIRST_WEEK_COL = 7 # column G

    Row = Struct.new(:user, :role, :department, :division, :code, :title, :weeks)

    # group: :project (one row per person x project) or :issue (per person x issue)
    def initialize(calculator, project_ids, group: :project)
      @calc = calculator
      @project_ids = project_ids
      @group = group.to_sym == :issue ? :issue : :project
    end

    def self.week_label(date)
      format('W%02d/%d', date.day, date.month)
    end

    def rows
      @rows ||= build_rows
    end

    def to_xlsx
      pkg = Axlsx::Package.new
      wb = pkg.workbook
      st = styles(wb)
      wb.add_worksheet(name: 'Capacity') do |ws|
        write_header(ws, st)
        rows.each { |r| write_row(ws, r, st) }
        finish(ws, st)
      end
      pkg.to_stream.read
    end

    private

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
                issue ? "##{issue.id} #{issue.subject}" : project.name, weeks)
      end.compact
      out.sort_by { |r| [r.user.to_s.downcase, r.title.to_s.downcase] }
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
        pct: s.add_style(num_fmt: 9, alignment: { horizontal: :right }, border: border),
        over: s.add_style(bg_color: 'FFC7CE', fg_color: '9C0006')
      }
    end

    def weeks
      @calc.weeks
    end

    def last_col_idx
      FIRST_WEEK_COL - 1 + weeks.size
    end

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
      last = Axlsx.col_ref(last_col_idx - 1)
      ws.add_row(Array.new(FIRST_WEEK_COL - 1) + weeks.each_index.map { |i|
        c = Axlsx.col_ref(FIRST_WEEK_COL - 1 + i)
        "=SUBTOTAL(9,#{c}#{FIRST_DATA_ROW}:#{c}#{[FIRST_DATA_ROW + rows.size - 1, FIRST_DATA_ROW].max})"
      }, style: st[:sub]) # row 6

      ws.merge_cells('B2:C2')
      ws.merge_cells('D2:F2')
      ws.merge_cells("G4:#{last}4") if weeks.size > 1
      %w[A B C D E F].each { |c| ws.merge_cells("#{c}4:#{c}5") }
      ws.rows[1].cells[1].style = st[:title]
    end

    def write_row(ws, r, st)
      vals = [r.user, r.role, r.department, r.division, r.code, r.title] +
             weeks.map { |w| (v = r.weeks[w]) && v > 0 ? (v / 100.0).round(3) : nil }
      ws.add_row(vals, style: Array.new(FIRST_WEEK_COL - 1, st[:text]) + Array.new(weeks.size, st[:pct]))
    end

    def finish(ws, st)
      first = FIRST_DATA_ROW
      last = [FIRST_DATA_ROW + rows.size - 1, FIRST_DATA_ROW].max
      ws.auto_filter = "A4:D#{last}" if rows.any?
      ws.sheet_view.pane do |p|
        p.top_left_cell = 'A4'
        p.state = :frozen
        p.y_split = 3
        p.x_split = 0
        p.active_pane = :bottom_left
      end
      widths = [22, 10, 10, 28, 20, 60] + Array.new(weeks.size, 8)
      ws.column_widths(*widths)
      c1 = Axlsx.col_ref(FIRST_WEEK_COL - 1)
      c2 = Axlsx.col_ref(last_col_idx - 1)
      ws.add_conditional_formatting("#{c1}6:#{c2}6",
        type: :cellIs, operator: :greaterThan, formula: '1', dxfId: over_dxf(ws, st), priority: 1)
    end

    def over_dxf(ws, st)
      ws.workbook.styles.add_style(bg_color: 'FFC7CE', fg_color: '9C0006', type: :dxf)
    end
  end
end
