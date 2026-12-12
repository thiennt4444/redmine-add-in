module RedmineCapacity
  # Weekly load per person (% of their weekly hours) for a project and its subprojects,
  # shaped for a heatmap table. Shows project names only, never issue subjects.
  class LoadHeatmap
    Cell = Struct.new(:percent, :breakdown) # breakdown: [[project_name, percent], ...]

    MIN_WEEKS = 4
    MAX_WEEKS = 26

    attr_reader :weeks

    def initialize(project, from: Date.today, weeks: 12, role: nil, calculator: nil)
      @role = role.presence
      @project_ids = project.self_and_descendants.pluck(:id)
      @calc = calculator || begin
        count = weeks.to_i.clamp(MIN_WEEKS, MAX_WEEKS)
        start = from.beginning_of_week
        WeeklyCalculator.new(@project_ids, start, start + 7 * count - 1)
      end
      @weeks = @calc.weeks
    end

    # Users that have any load in the period (and the chosen role, if any), sorted by name.
    def users
      @users ||= begin
        list = User.where(id: entries_by_cell.keys.map(&:first).uniq).sort_by { |u| u.name.downcase }
        @role ? list.select { |u| role_names(u).include?(@role) } : list
      end
    end

    # Role names held by project members in this project tree, in Redmine's role order.
    def roles
      @roles ||= Role.givable.joins(:members).where(members: { project_id: @project_ids }).distinct
                     .sort_by(&:position).map(&:name)
    end

    # [[role name, [users]], ...] in role order. A person with several roles is listed under each.
    def groups
      @groups ||= begin
        names = roles.select { |r| @role.nil? || r == @role }
        grouped = names.map { |r| [r, users.select { |u| role_names(u).include?(r) }] }
        grouped.reject { |_, us| us.empty? }
      end
    end

    # Average load of a group of users in one week (percent).
    def average(users, week)
      return 0.0 if users.empty?
      (users.sum { |u| cell(u, week).percent } / users.size).round(1)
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

    def role_names(user)
      @role_names ||= Member.where(project_id: @project_ids).includes(:roles).each_with_object(Hash.new { |hh, k| hh[k] = Set.new }) do |m, hh|
        m.roles.each { |r| hh[m.user_id] << r.name }
      end
      @role_names[user.id]
    end

    def entries_by_cell
      @entries_by_cell ||= @calc.entries.group_by { |e| [e.user_id, e.week_start] }
    end
  end
end
