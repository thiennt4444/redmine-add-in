require File.expand_path('../../../../../test/test_helper', __FILE__)

class CapacityAllocationsControllerTest < Redmine::ControllerTest
  tests CapacityAllocationsController
  fixtures :projects, :users, :members, :member_roles, :roles, :enabled_modules, :issues, :trackers,
           :issue_statuses, :enumerations, :projects_trackers

  def setup
    EnabledModule.create!(project_id: 1, name: 'capacity')
    Role.find(1).add_permission!(:view_capacity)
    Role.find(1).add_permission!(:manage_capacity)
    @request.session[:user_id] = 2
  end

  def test_index
    get :index, params: { project_id: 1 }
    assert_response :success
  end

  def test_create
    assert_difference 'ResourceAllocation.count' do
      post :create, params: { project_id: 1, resource_allocation: {
        user_id: 2, start_date: '2026-01-05', end_date: '2026-01-09', percent: 60 } }
    end
    assert_redirected_to '/projects/ecookbook/allocations'
  end

  def test_create_invalid
    assert_no_difference 'ResourceAllocation.count' do
      post :create, params: { project_id: 1, resource_allocation: {
        user_id: 2, start_date: '2026-01-09', end_date: '2026-01-05', percent: 60 } }
    end
    assert_response :success
  end

  def test_denied_without_permission
    Role.find(1).remove_permission!(:manage_capacity)
    post :create, params: { project_id: 1, resource_allocation: { user_id: 2 } }
    assert_response :forbidden
  end
end
