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
      { tasks: with_groups(issues.first(MAX_TASKS), deps),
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

    # Issues ordered by project tree, each project preceded by a summary row
    # when more than one project is shown.
    def with_groups(issues, deps)
      issues = issues.sort_by { |i| [i.project.lft.to_i, i.project_id, i.root_id.to_i, i.lft.to_i] }
      tasks = issues.map { |i| task(i, deps[i.id]) }
      return tasks if issues.map(&:project_id).uniq.size < 2

      out = []
      issues.zip(tasks).chunk_while { |(a, _), (b, _)| a.project_id == b.project_id }.each do |chunk|
        out << group_task(chunk.first.first.project, chunk.map(&:last))
        out.concat(chunk.map(&:last))
      end
      out
    end

    def group_task(project, tasks)
      done = (tasks.sum { |t| t[:progress] } / tasks.size.to_f).round
      depth = [project.ancestors.size - @project.ancestors.size, 0].max
      {
        id: "p#{project.id}",
        name: ('› ' * depth) + project.name,
        start: tasks.map { |t| t[:start] }.min,
        end: tasks.map { |t| t[:end] }.max,
        progress: done,
        dependencies: [],
        custom_class: 'gp-group',
        is_group: true,
        project_id: project.id,
        project: project.name,
        url: Rails.application.routes.url_helpers.project_path(project)
      }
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
        subject: issue.subject,
        start: "#{start} 00:00:00",
        end: "#{due} 23:59:59",
        progress: issue.done_ratio.to_i,
        dependencies: Array(deps),
        custom_class: css_class(issue, due, closed),
        issue_id: issue.id,
        editable: editable?(issue),
        lock_version: issue.lock_version,
        project_id: issue.project_id,
        url: Rails.application.routes.url_helpers.issue_path(issue),
        project: issue.project.name,
        status: issue.status.name,
        assignee: issue.assigned_to&.name.to_s,
        start_date: start.to_s,
        due_date: due.to_s
      }
    end

    # Dates can be changed from the chart only when the user holds the plugin permission,
    # may edit the issue, and the workflow allows editing both dates (not derived from children).
    def editable?(issue)
      @user.allowed_to?(:edit_gantt_plus, issue.project) &&
        issue.attributes_editable?(@user) &&
        issue.safe_attribute?('start_date', @user) &&
        issue.safe_attribute?('due_date', @user)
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
