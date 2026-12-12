module RedmineCapacity
  # Derives, for a work item (one issue, or a whole project when no issue is given):
  #   * the weekly status (one of STATES), from the issue status history;
  #   * the current schedule health (one of PROGRESS).
  class ItemStatus
    STATES = ['Mới tiếp nhận', 'Phân tích', 'Lập trình', 'UAT', 'Sẵn sàng triển khai',
              'Giám sát sau goLive', 'Hoàn thành', 'Tạm dừng', 'goLive'].freeze
    PROGRESS = ['Đúng tiến độ', 'Trễ tiến độ', 'Nguy cơ', 'Sớm tiến độ'].freeze
    DEFAULT_MAP = {
      'new' => 'Mới tiếp nhận', 'feedback' => 'Phân tích', 'in progress' => 'Lập trình',
      'resolved' => 'UAT', 'closed' => 'Hoàn thành', 'rejected' => 'Tạm dừng'
    }.freeze
    THRESHOLD = 0.2 # done-vs-planned gap that counts as early / at risk

    def initialize(today: Date.today, status_map: Setting.plugin_redmine_capacity['status_map'])
      @today = today
      @custom = parse_map(status_map)
      @statuses = IssueStatus.all.index_by(&:id)
    end

    # { week_start => state or '' } ; future weeks are blank.
    def weekly_states(project_id, issue_id, week_starts)
      issues = issues_for(project_id, issue_id)
      week_starts.map do |ws|
        d = [ws + 6, @today].min
        [ws, ws > @today ? '' : state_at(issues, d)]
      end.to_h
    end

    def progress(project_id, issue_id)
      issues = issues_for(project_id, issue_id)
      return PROGRESS[0] if issues.empty?
      open = issues.reject { |i| i.status.is_closed? }
      return PROGRESS[1] if open.any? { |i| i.due_date && i.due_date < @today }
      return PROGRESS[0] if open.empty?
      starts = issues.filter_map(&:start_date)
      dues = issues.filter_map(&:due_date)
      return PROGRESS[0] if starts.empty? || dues.empty?
      span = (dues.max - starts.min).to_f
      return PROGRESS[0] if span <= 0
      planned = ((@today - starts.min).to_f / span).clamp(0.0, 1.0)
      diff = weighted_done(issues) - planned
      return PROGRESS[3] if diff >= THRESHOLD
      return PROGRESS[2] if diff <= -THRESHOLD
      PROGRESS[0]
    end

    def map_status(status)
      return '' unless status
      key = status.name.to_s.downcase
      @custom[key] || STATES.find { |s| s.downcase == key } || DEFAULT_MAP[key] ||
        (status.is_closed? ? 'Hoàn thành' : 'Lập trình')
    end

    private

    def parse_map(text)
      text.to_s.each_line.filter_map do |line|
        from, to = line.split('=', 2).map { |s| s.to_s.strip }
        [from.downcase, to] if from.present? && to.present?
      end.to_h
    end

    def weighted_done(issues)
      total = issues.sum { |i| (i.estimated_hours || 1).to_f }
      return 0.0 if total <= 0
      issues.sum { |i| (i.estimated_hours || 1).to_f * i.done_ratio.to_i / 100.0 } / total
    end

    def issues_for(project_id, issue_id)
      @issues ||= {}
      @issues[[project_id, issue_id]] ||= begin
        list = issue_id ? Issue.where(id: issue_id) : Issue.where(project_id: project_id)
        list = list.includes(:status).to_a
        load_timelines(list)
        list
      end
    end

    # @timeline[issue_id] = [[time, status_id], ...] sorted by time
    def load_timelines(issues)
      @timeline ||= {}
      todo = issues.reject { |i| @timeline.key?(i.id) }
      return if todo.empty?
      rows = JournalDetail.joins(:journal)
                          .where(journals: { journalized_type: 'Issue', journalized_id: todo.map(&:id) },
                                 property: 'attr', prop_key: 'status_id')
                          .order('journals.created_on')
                          .pluck('journals.journalized_id', 'journals.created_on', :old_value, :value)
      by_issue = rows.group_by(&:first)
      todo.each do |i|
        changes = by_issue[i.id] || []
        initial = changes.empty? ? i.status_id : changes.first[2].to_i
        @timeline[i.id] = [[i.created_on, initial]] + changes.map { |_, t, _, v| [t, v.to_i] }
      end
    end

    def state_at(issues, date)
      eod = date.to_time.end_of_day
      live = issues.filter_map do |i|
        entries = @timeline[i.id].select { |t, _| t <= eod }
        next if entries.empty?
        time, sid = entries.last
        [time, @statuses[sid]]
      end
      return '' if live.empty?
      open = live.reject { |_, s| s.nil? || s.is_closed? }
      return 'Hoàn thành' if open.empty?
      map_status(open.max_by(&:first).last)
    end
  end
end
