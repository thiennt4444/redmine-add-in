require File.expand_path('../../../../../test/test_helper', __FILE__)
require 'zip'

class CapacityExportTest < Redmine::ControllerTest
  tests CapacityController
  fixtures :projects, :users, :members, :member_roles, :roles, :enabled_modules, :issues, :trackers,
           :issue_statuses, :enumerations, :projects_trackers

  MON = Date.new(2026, 1, 5)

  def setup
    Setting.non_working_week_days = %w[6 7]
    Setting.plugin_redmine_capacity = { 'weekly_hours' => '40', 'holidays' => '' }
    ResourceAllocation.delete_all
    EnabledModule.create!(project_id: 1, name: 'capacity')
    Role.find(1).add_permission!(:view_capacity)
    @request.session[:user_id] = 2
    ResourceAllocation.create!(user_id: 2, project_id: 1, start_date: MON, end_date: MON + 4, percent: 50)
  end

  def sheet_xml(body, n = 2)
    Zip::File.open_buffer(StringIO.new(body)) { |z| return z.read("xl/worksheets/sheet#{n}.xml").force_encoding("UTF-8") }
  end

  def workbook_xml(body)
    Zip::File.open_buffer(StringIO.new(body)) { |z| return z.read("xl/workbook.xml").force_encoding("UTF-8") }
  end

  def test_export_xlsx_layout
    get :export, params: { project_id: 1, from: MON.to_s, weeks: 2 }
    assert_response :success
    assert_match(/spreadsheetml/, response.media_type)
    xml = sheet_xml(response.body)
    assert_includes xml, 'W05/1'
    assert_includes xml, 'W12/1'
    assert_includes xml, User.find(2).name
    assert_includes xml, 'ecookbook'
    assert_includes xml, '<v>0.5</v>'
    assert_includes xml, 'SUBTOTAL(9,G7:G7)'
  end

  def test_sheets_and_division_dropdown
    get :export, params: { project_id: 1, from: MON.to_s, weeks: 2 }
    wb = workbook_xml(response.body)
    %w[Danh Capacity Projects].each { |n| assert_includes wb, n }
    cap = sheet_xml(response.body, 2)
    assert_match(/<dataValidation[^>]*type="list"[^>]*>/, cap)
    assert_includes cap, "'Danh mục'!$A$3:$A$6"
    assert_includes sheet_xml(response.body, 1), 'Phát triển Ngân hàng lõi'
  end

  def test_custom_divisions_setting
    Setting.plugin_redmine_capacity = Setting.plugin_redmine_capacity.merge('divisions' => "A\nB\nC")
    get :export, params: { project_id: 1, from: MON.to_s, weeks: 1 }
    assert_includes sheet_xml(response.body, 2), "$A$3:$A$5"
  end

  def test_projects_sheet_lists_item_with_dropdowns
    get :export, params: { project_id: 1, from: MON.to_s, weeks: 2 }
    xml = sheet_xml(response.body, 3)
    assert_includes xml, 'ecookbook'
    assert_includes xml, "'Danh mục'!$E$3:$E$6"
    assert_includes xml, "'Danh mục'!$C$3:$C$11"
  end

  def test_export_without_data_still_builds
    ResourceAllocation.delete_all
    get :export, params: { project_id: 1, from: MON.to_s, weeks: 1 }
    assert_response :success
  end

  def test_export_denied_without_permission
    Role.find(1).remove_permission!(:view_capacity)
    get :export, params: { project_id: 1 }
    assert_response :forbidden
  end

  def test_export_role_filter
    get :export, params: { project_id: 1, from: MON.to_s, weeks: 1, role: 'Developer' }
    assert_response :success
    assert_not_includes sheet_xml(response.body, 2), User.find(2).name
    get :export, params: { project_id: 1, from: MON.to_s, weeks: 1, role: 'Manager' }
    assert_includes sheet_xml(response.body, 2), User.find(2).name
  end

  def test_team_load_sheet
    get :export, params: { project_id: 1, from: MON.to_s, weeks: 2 }
    wb = workbook_xml(response.body)
    assert_includes wb, 'Team load'
    xml = sheet_xml(response.body, 4)
    assert_includes xml, User.find(2).name
    assert_includes xml, 'Manager (1)'
    assert_includes xml, '<v>0.5</v>'
    assert_includes xml, 'W05/1'
  end
end
