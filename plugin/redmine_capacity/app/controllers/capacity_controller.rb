class CapacityController < ApplicationController
  before_action :find_project_by_project_id, :authorize

  def index; end
end
