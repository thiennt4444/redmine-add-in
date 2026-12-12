class CapacityController < ApplicationController
  before_action :find_project_by_project_id, :authorize

  def index
    @members = @project.users.active.sorted.to_a
    @hours = @members.index_with { |u| UserCapacity.hours_for(u) }
    from = parse_date(params[:from]) || Date.today
    @calc = RedmineCapacity::WeeklyCalculator.new(@project.self_and_descendants.pluck(:id), from, from + 27)
    @totals = @calc.totals
    @role_names = Role.givable.joins(:members).where(members: { project_id: @project.self_and_descendants.pluck(:id) })
                      .distinct.sort_by(&:position).map(&:name)
  end

  def export
    from = parse_date(params[:from]) || Date.today
    weeks = params[:weeks].to_i.clamp(1, 52)
    weeks = 15 if params[:weeks].blank?
    ids = @project.self_and_descendants.pluck(:id)
    calc = RedmineCapacity::WeeklyCalculator.new(ids, from, from.beginning_of_week + 7 * weeks - 1)
    group = params[:group] == 'issue' ? :issue : :project
    data = RedmineCapacity::XlsxExporter.new(calc, ids, group: group, role: params[:role], project: @project).to_xlsx
    send_data data, filename: "capacity_#{@project.identifier}_#{from.beginning_of_week}.xlsx",
                    type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
  end

  def update_hours
    ok = true
    (params[:hours] || {}).each do |uid, val|
      user = @project.users.find_by(id: uid) or next
      rec = UserCapacity.find_or_initialize_by(user_id: user.id)
      rec.weekly_hours = val
      ok &&= rec.save
    end
    flash[ok ? :notice : :error] = ok ? l(:notice_successful_update) : l(:error_capacity_hours)
    redirect_to project_capacity_path(@project)
  end

  private

  def parse_date(str)
    str.present? ? Date.parse(str) : nil
  rescue ArgumentError
    nil
  end
end
