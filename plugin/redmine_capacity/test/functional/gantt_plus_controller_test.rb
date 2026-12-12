require File.expand_path('../../../../../test/test_helper', __FILE__)

class GanttPlusControllerTest < Redmine::ControllerTest
  tests GanttPlusController
  fixtures :projects, :users, :members, :member_roles, :roles, :enabled_modules, :issues, :trackers,
           :issue_statuses, :enumerations, :projects_trackers

  def setup
    EnabledModule.create!(project_id: 1, name: 'capacity')
    Role.find(1).add_permission!(:view_gantt_plus)
    @request.session[:user_id] = 2
  end

  def test_index_renders_container
    get :index, params: { project_id: 1 }
    assert_response :success
    assert_select 'div#gantt-plus[data-url]'
  end

  def test_data_json
    Issue.where(project_id: 1).first.update_columns(start_date: Date.today, due_date: Date.today + 3)
    get :data, params: { project_id: 1 }
    assert_response :success
    body = JSON.parse(response.body)
    assert body['tasks'].is_a?(Array)
    assert body.key?('today')
  end

  def test_denied_without_permission
    Role.find(1).remove_permission!(:view_gantt_plus)
    get :data, params: { project_id: 1 }
    assert_response :forbidden
  end
end
