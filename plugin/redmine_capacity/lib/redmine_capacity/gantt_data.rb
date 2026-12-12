module RedmineCapacity
  # JSON for the interactive Gantt (Frappe Gantt task format).
  # Only issues the user may see, with at least one planning date.
  class GanttData
    MAX_TASKS = 1000

    def initialize(project, user, show_closed: false, today: Date.today)
      @project = project
      @user = user
      @show_closed = show_closed
      @today = today
    end

    def as_json(*)
      issues = load_issues
      shown = issues.map(&:id).to_set
      deps = dependencies(shown)
      { tasks: issues.first(MAX_TASKS).map { |i| task(i, deps[i.id]) },
        truncated: issues.size > MAX_TASKS,
        today: @today.to_s }
    end

    private

    def load_issues
      ids = @project.self_and_descendants.pluck(:id)
      scope = Issue.visible(@user).where(project_id: ids)
                   .where('issues.start_date IS NOT NULL OR issues.due_date IS NOT NULL')
      scope = scope.open unless @show_closed
      scope.includes(:project, :status, :assigned_to)
           .order(:project_id, :root_id, :lft).limit(MAX_TASKS + 1).to_a
    end

    # { issue_id => ["i12", ...] } : "precedes" means the target depends on the source.
    def dependencies(shown)
      return {} if shown.empty?
      IssueRelation.where(relation_type: IssueRelation::TYPE_PRECEDES,
                          issue_from_id: shown.to_a, issue_to_id: shown.to_a)
                   .each_with_object(Hash.new { |h, k| h[k] = [] }) do |r, h|
        h[r.issue_to_id] << "i#{r.issue_from_id}"
      end
    end

    def task(issue, deps)
      start = issue.start_date || issue.due_date
      due = issue.due_date || issue.start_date
      due = start if due < start
      closed = issue.closed?
      {
        id: "i#{issue.id}",
        name: label(issue),
        start: "#{start} 00:00:00",
        end: "#{due} 23:59:59",
        progress: issue.done_ratio.to_i,
        dependencies: Array(deps),
        custom_class: css_class(issue, due, closed),
        issue_id: issue.id,
        url: Rails.application.routes.url_helpers.issue_path(issue),
        project: issue.project.name,
        status: issue.status.name,
        assignee: issue.assigned_to&.name.to_s,
        start_date: start.to_s,
        due_date: due.to_s
      }
    end

    def label(issue)
      prefix = issue.project_id == @project.id ? '' : "[#{issue.project.name}] "
      "#{prefix}##{issue.id} #{issue.subject}"
    end

    def css_class(_issue, due, closed)
      return 'gp-closed' if closed
      due < @today ? 'gp-late' : 'gp-open'
    end
  end
end
