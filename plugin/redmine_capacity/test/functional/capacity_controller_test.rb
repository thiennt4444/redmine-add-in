require File.expand_path('../../../../../test/test_helper', __FILE__)

class CapacityControllerTest < Redmine::ControllerTest
  tests CapacityController
  fixtures :projects, :users, :members, :member_roles, :roles, :enabled_modules, :issues, :trackers,
           :issue_statuses, :enumerations, :projects_trackers

  def setup
    EnabledModule.create!(project_id: 1, name: 'capacity')
    Role.find(1).add_permission!(:view_capacity)
    @request.session[:user_id] = 2
  end

  def test_index_shows_weekly_load
    ResourceAllocation.create!(user_id: 2, project_id: 1, start_date: Date.today.beginning_of_week,
                               end_date: Date.today.beginning_of_week + 4, percent: 100)
    get :index, params: { project_id: 1 }
    assert_response :success
    assert_select 'h3', text: /Weekly load/
  end

  def test_index_with_bad_date_param
    get :index, params: { project_id: 1, from: 'garbage' }
    assert_response :success
  end
end
