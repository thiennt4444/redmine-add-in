class CapacityController < ApplicationController
  before_action :find_project_by_project_id, :authorize

  def index
    @members = @project.users.active.sorted.to_a
    @hours = @members.index_with { |u| UserCapacity.hours_for(u) }
    from = begin
      params[:from].present? ? Date.parse(params[:from]) : Date.today
    rescue ArgumentError
      Date.today
    end
    @calc = RedmineCapacity::WeeklyCalculator.new(@project.self_and_descendants.pluck(:id), from, from + 27)
    @totals = @calc.totals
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
end
