class GanttPlusController < ApplicationController
  menu_item :gantt_plus
  before_action :find_project_by_project_id, :authorize

  def index
    @show_closed = params[:closed] == '1'
    @can_see_load = User.current.allowed_to?(:view_capacity, @project)
    return unless @can_see_load

    from = parse_iso(params[:heat_from]) || Date.today
    @heat = RedmineCapacity::LoadHeatmap.new(@project, from: from, weeks: params[:heat_weeks] || 12,
                                                role: params[:heat_role])
  end

  def data
    gantt = RedmineCapacity::GanttData.new(@project, User.current, show_closed: params[:closed] == '1')
    render json: gantt.as_json
  end

  # PATCH: change the start/due dates of one issue, the way the issue form would.
  def update_issue
    ids = @project.self_and_descendants.pluck(:id)
    issue = Issue.visible(User.current).where(project_id: ids).find_by(id: params[:id])
    return render_404 unless issue
    return render_forbidden_json unless allowed_for?(issue)

    start = parse_iso(params[:start_date])
    due = parse_iso(params[:due_date])
    return render json: { errors: ['Invalid date'] }, status: :unprocessable_entity unless start && due

    version = Integer(params[:lock_version].to_s, exception: false)
    return render json: { errors: ['lock_version is required'] }, status: :unprocessable_entity unless version

    issue.init_journal(User.current)
    issue.lock_version = version # optimistic lock: save fails if someone else changed the issue
    issue.safe_attributes = { 'start_date' => start.to_s, 'due_date' => due.to_s }
    unless issue.start_date == start && issue.due_date == due
      return render_forbidden_json
    end

    if issue.save
      render json: { ok: true }
    else
      render json: { errors: issue.errors.full_messages }, status: :unprocessable_entity
    end
  rescue ActiveRecord::StaleObjectError
    render json: { errors: [l(:label_gantt_conflict)], conflict: true }, status: :conflict
  end

  private

  def allowed_for?(issue)
    User.current.allowed_to?(:edit_gantt_plus, issue.project) && issue.attributes_editable?(User.current)
  end

  def render_forbidden_json
    render json: { errors: [l(:label_gantt_read_only)] }, status: :forbidden
  end

  def parse_iso(str)
    Date.iso8601(str.to_s)
  rescue ArgumentError
    nil
  end
end
