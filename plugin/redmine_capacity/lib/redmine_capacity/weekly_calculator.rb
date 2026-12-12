module RedmineCapacity
  # Computes weekly load (% of weekly hours) per user, per project/issue.
  #
  # Sources, in priority order:
  #   1. ResourceAllocation rows (explicit %).
  #      A whole-project allocation (no issue) replaces the issue-derived load of that
  #      user in that project for the weeks it covers.
  #   2. Open issues with assignee, start/due date and estimated_hours. Remaining hours
  #      (estimated * (1 - done_ratio)) are spread evenly over working days from today
  #      (or start date) to the due date. Skipped when an allocation already covers that issue + user.
  # Working days: Redmine non_working_week_days setting minus plugin "holidays" setting.
  class WeeklyCalculator
    Entry = Struct.new(:user_id, :project_id, :issue_id, :week_start, :percent, :hours, :source)

    def initialize(project_ids, from, to, today: Date.today)
      @today = today
      @project_ids = Array(project_ids)
      @from = from.beginning_of_week
      @to = to.end_of_week
      @hours_cache = {}
    end

    def weeks
      (@from..@to).step(7).to_a
    end

    def entries
      @entries ||= (allocation_entries + issue_entries).sort_by { |e| [e.user_id, e.week_start, e.project_id] }
    end

    # { [user_id, week_start] => total percent }
    def totals
      sums = Hash.new(0.0)
      entries.each { |e| sums[[e.user_id, e.week_start]] += e.percent }
      sums.transform_values { |v| v.round(1) }.tap { |h| h.default = 0.0 }
    end

    def working_days(from, to)
      return 0 if to < from
      (from..to).count { |d| working_day?(d) }
    end

    def working_day?(date)
      !non_working_wdays.include?(date.cwday) && !holidays.include?(date)
    end

    private

    def non_working_wdays
      @nwd ||= Array(Setting.non_working_week_days).map(&:to_i)
    end

    def holidays
      @holidays ||= Setting.plugin_redmine_capacity['holidays'].to_s.split(/[\s,;]+/).filter_map do |s|
        begin
          Date.parse(s)
        rescue ArgumentError
          nil
        end
      end
    end

    def weekly_hours(user_id)
      @hours_cache[user_id] ||= begin
        u = User.find_by(id: user_id)
        u ? UserCapacity.hours_for(u) : 40.0
      end
    end

    def allocation_entries
      @allocation_entries ||= build_allocation_entries
    end

    # [user_id, project_id, week_start] covered by a whole-project allocation (no issue).
    # Such an allocation replaces the load derived from that user's issues in that project.
    def project_cover
      allocation_entries
      @project_cover
    end

    def build_allocation_entries
      @project_cover = Set.new
      ResourceAllocation.where(project_id: @project_ids).overlapping(@from, @to).flat_map do |a|
        weeks.filter_map do |ws|
          week_wd = working_days(ws, ws + 6)
          next if week_wd.zero?
          ov = working_days([a.start_date, ws].max, [a.end_date, ws + 6].min)
          next if ov.zero?
          pct = a.percent * ov.to_f / week_wd
          @project_cover << [a.user_id, a.project_id, ws] if a.issue_id.nil?
          Entry.new(a.user_id, a.project_id, a.issue_id, ws, pct.round(1),
                    (pct / 100 * weekly_hours(a.user_id)).round(1), :allocation)
        end
      end
    end

    def issue_entries
      covered = ResourceAllocation.where(project_id: @project_ids).where.not(issue_id: nil)
                                  .pluck(:user_id, :issue_id).to_set
      scope = Issue.open.where(project_id: @project_ids)
                   .where(assigned_to_id: User.select(:id))
                   .where.not(start_date: nil).where.not(due_date: nil)
                   .where('estimated_hours > 0')
                   .where('start_date <= ? AND due_date >= ?', @to, @from)
      scope.flat_map do |i|
        next [] if covered.include?([i.assigned_to_id, i.id])
        remaining = i.estimated_hours.to_f * (100 - i.done_ratio.to_i) / 100
        next [] if remaining <= 0
        # Remaining work is spread from today (or start date) to the due date.
        # Overdue issues count in the current period.
        from = [i.start_date, @today].max
        to = [i.due_date, @today].max
        total_wd = working_days(from, to)
        next [] if total_wd.zero?
        daily = remaining / total_wd
        weeks.filter_map do |ws|
          next if project_cover.include?([i.assigned_to_id, i.project_id, ws])
          ov = working_days([from, ws].max, [to, ws + 6].min)
          next if ov.zero?
          hours = daily * ov
          Entry.new(i.assigned_to_id, i.project_id, i.id, ws,
                    (hours / weekly_hours(i.assigned_to_id) * 100).round(1), hours.round(1), :issue)
        end
      end
    end
  end
end
