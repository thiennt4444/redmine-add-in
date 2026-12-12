module RedmineCapacity
  # Computes weekly load (% of weekly hours) per user, per project/issue.
  #
  # Sources, in priority order:
  #   1. ResourceAllocation rows (explicit %).
  #   2. Open issues with assignee, start/due date and estimated_hours, spread evenly
  #      over working days. Skipped when an allocation already covers that issue + user.
  # Working days: Redmine non_working_week_days setting minus plugin "holidays" setting.
  class WeeklyCalculator
    Entry = Struct.new(:user_id, :project_id, :issue_id, :week_start, :percent, :hours, :source)

    def initialize(project_ids, from, to)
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
      ResourceAllocation.where(project_id: @project_ids).overlapping(@from, @to).flat_map do |a|
        weeks.filter_map do |ws|
          week_wd = working_days(ws, ws + 6)
          next if week_wd.zero?
          ov = working_days([a.start_date, ws].max, [a.end_date, ws + 6].min)
          next if ov.zero?
          pct = a.percent * ov.to_f / week_wd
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
        total_wd = working_days(i.start_date, i.due_date)
        next [] if total_wd.zero?
        daily = i.estimated_hours.to_f / total_wd
        weeks.filter_map do |ws|
          ov = working_days([i.start_date, ws].max, [i.due_date, ws + 6].min)
          next if ov.zero?
          hours = daily * ov
          Entry.new(i.assigned_to_id, i.project_id, i.id, ws,
                    (hours / weekly_hours(i.assigned_to_id) * 100).round(1), hours.round(1), :issue)
        end
      end
    end
  end
end
