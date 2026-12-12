class GanttPlusController < ApplicationController
  menu_item :gantt_plus
  before_action :find_project_by_project_id, :authorize

  def index
    @show_closed = params[:closed] == '1'
  end

  def data
    gantt = RedmineCapacity::GanttData.new(@project, User.current, show_closed: params[:closed] == '1')
    render json: gantt.as_json
  end
end
