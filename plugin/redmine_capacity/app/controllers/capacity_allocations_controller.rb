class CapacityAllocationsController < ApplicationController
  before_action :find_project_by_project_id, :authorize
  before_action :find_allocation, only: [:edit, :update, :destroy]

  def index
    @allocations = ResourceAllocation.where(project_id: @project.id)
                                     .includes(:user, :issue).order(:start_date, :user_id)
  end

  def new
    @allocation = ResourceAllocation.new(project: @project, start_date: Date.today,
                                         end_date: Date.today + 4, percent: 50)
  end

  def create
    @allocation = ResourceAllocation.new(allocation_params.merge(project_id: @project.id))
    if @allocation.save
      redirect_to project_allocations_path(@project), notice: l(:notice_successful_create)
    else
      render :new
    end
  end

  def edit; end

  def update
    if @allocation.update(allocation_params)
      redirect_to project_allocations_path(@project), notice: l(:notice_successful_update)
    else
      render :edit
    end
  end

  def destroy
    @allocation.destroy
    redirect_to project_allocations_path(@project), notice: l(:notice_successful_delete)
  end

  private

  def find_allocation
    @allocation = ResourceAllocation.where(project_id: @project.id).find(params[:id])
  end

  def allocation_params
    params.require(:resource_allocation).permit(:user_id, :issue_id, :start_date, :end_date, :percent)
  end
end
