module RedmineCapacity
  # Weekly load per person (% of their weekly hours) for a project and its subprojects,
  # shaped for a heatmap table. Shows project names only, never issue subjects.
  class LoadHeatmap
    Cell = Struct.new(:percent, :breakdown) # breakdown: [[project_name, percent], ...]

    MIN_WEEKS = 4
    MAX_WEEKS = 26

    attr_reader :weeks

    def initialize(project, from: Date.today, weeks: 12)
      count = weeks.to_i.clamp(MIN_WEEKS, MAX_WEEKS)
      start = from.beginning_of_week
      ids = project.self_and_descendants.pluck(:id)
      @calc = WeeklyCalculator.new(ids, start, start + 7 * count - 1)
      @weeks = @calc.weeks
    end

    # Users that have any load in the period, sorted by name.
    def users
      @users ||= User.where(id: entries_by_cell.keys.map(&:first).uniq).sort_by { |u| u.name.downcase }
    end

    def cell(user, week)
      es = entries_by_cell[[user.id, week]]
      return Cell.new(0.0, []) if es.blank?
      names = Project.where(id: es.map(&:project_id).uniq).pluck(:id, :name).to_h
      parts = es.group_by(&:project_id).map { |pid, l| [names[pid].to_s, l.sum(&:percent).round(1)] }
      Cell.new(es.sum(&:percent).round(1), parts.sort_by { |n, p| [-p, n] })
    end

    # 0 = no load, 1 = under 50%, 2 = 50-80%, 3 = 80-100%, 4 = over 100%.
    def self.level(percent)
      p = percent.to_f
      return 0 if p <= 0
      return 1 if p < 50
      return 2 if p < 80
      return 3 if p <= 100
      4
    end

    private

    def entries_by_cell
      @entries_by_cell ||= @calc.entries.group_by { |e| [e.user_id, e.week_start] }
    end
  end
end
