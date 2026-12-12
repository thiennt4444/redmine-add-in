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

  D = Date.new(2026, 3, 2)

  def patch_dates(id, start, due, project: 1, lock: :current)
    lock = Issue.find_by(id: id)&.lock_version if lock == :current
    params = { project_id: project, id: id, start_date: start, due_date: due }
    params[:lock_version] = lock unless lock.nil?
    patch :update_issue, params: params
  end

  def editable_issue
    Role.find(1).add_permission!(:edit_gantt_plus)
    Role.find(1).add_permission!(:edit_issues)
    Issue.generate!(project_id: 1, assigned_to_id: 2, start_date: D, due_date: D + 2)
  end

  def test_update_issue_changes_dates_and_writes_journal
    i = editable_issue
    assert_difference 'Journal.count', 1 do
      patch_dates(i.id, (D + 7).to_s, (D + 9).to_s)
    end
    assert_response :success
    assert_equal({ 'ok' => true }, JSON.parse(response.body))
    i.reload
    assert_equal D + 7, i.start_date
    assert_equal D + 9, i.due_date
  end

  def test_update_issue_rejects_bad_dates
    i = editable_issue
    patch_dates(i.id, 'nope', (D + 1).to_s)
    assert_response :unprocessable_entity
    patch_dates(i.id, (D + 5).to_s, (D + 1).to_s) # due before start
    assert_response :unprocessable_entity
    assert_equal D, i.reload.start_date
  end

  def test_update_issue_needs_plugin_permission
    i = editable_issue
    Role.find(1).remove_permission!(:edit_gantt_plus)
    patch_dates(i.id, (D + 7).to_s, (D + 9).to_s)
    assert_response :forbidden
    assert_equal D, i.reload.start_date
  end

  def test_update_issue_needs_issue_edit_permission
    i = editable_issue
    Role.find(1).remove_permission!(:edit_issues)
    patch_dates(i.id, (D + 7).to_s, (D + 9).to_s)
    assert_response :forbidden
    assert_equal D, i.reload.start_date
  end

  def test_update_issue_unknown_issue_is_404
    editable_issue
    patch_dates(999_999, D.to_s, D.to_s)
    assert_response :not_found
  end

  def test_data_marks_editable
    i = editable_issue
    get :data, params: { project_id: 1 }
    t = JSON.parse(response.body)['tasks'].find { |x| x['issue_id'] == i.id }
    assert_equal true, t['editable']
    Role.find(1).remove_permission!(:edit_gantt_plus)
    get :data, params: { project_id: 1 }
    t = JSON.parse(response.body)['tasks'].find { |x| x['issue_id'] == i.id }
    assert_equal false, t['editable']
  end

  def test_update_issue_conflict_when_changed_by_someone_else
    i = editable_issue
    seen = i.lock_version
    Issue.find(i.id).update!(subject: 'Edited elsewhere') # bumps lock_version
    assert_no_difference 'Journal.count' do
      patch_dates(i.id, (D + 7).to_s, (D + 9).to_s, lock: seen)
    end
    assert_response :conflict
    assert_equal true, JSON.parse(response.body)['conflict']
    assert_equal D, i.reload.start_date
  end

  def test_update_issue_requires_lock_version
    i = editable_issue
    patch_dates(i.id, (D + 7).to_s, (D + 9).to_s, lock: nil)
    assert_response :unprocessable_entity
    assert_equal D, i.reload.start_date
  end

  def test_data_includes_lock_version
    i = editable_issue
    get :data, params: { project_id: 1 }
    t = JSON.parse(response.body)['tasks'].find { |x| x['issue_id'] == i.id }
    assert_equal i.lock_version, t['lock_version']
  end

  def test_index_shows_heatmap_with_view_capacity
    Role.find(1).add_permission!(:view_capacity)
    ResourceAllocation.delete_all
    ResourceAllocation.create!(user_id: 2, project_id: 1, start_date: Date.today.beginning_of_week,
                               end_date: Date.today.beginning_of_week + 4, percent: 100)
    get :index, params: { project_id: 1 }
    assert_response :success
    assert_select 'table.gp-heat'
    assert_select 'td.gp-h3', minimum: 1
  end

  def test_index_hides_heatmap_without_view_capacity
    Role.find(1).remove_permission!(:view_capacity)
    get :index, params: { project_id: 1 }
    assert_response :success
    assert_select 'table.gp-heat', false
  end
end
