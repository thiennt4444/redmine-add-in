require File.expand_path('../../../../../test/test_helper', __FILE__)

class LoadHeatmapTest < ActiveSupport::TestCase
  fixtures :projects, :users, :members, :member_roles, :roles, :issues, :trackers, :enabled_modules,
           :issue_statuses, :enumerations, :projects_trackers

  MON = Date.new(2026, 1, 5)

  def setup
    Setting.non_working_week_days = %w[6 7]
    Setting.plugin_redmine_capacity = { 'weekly_hours' => '40', 'holidays' => '' }
    ResourceAllocation.delete_all
    Issue.update_all(estimated_hours: nil)
    @project = Project.find(1)
  end

  def alloc(project_id, percent, user_id: 2)
    ResourceAllocation.create!(user_id: user_id, project_id: project_id, start_date: MON,
                               end_date: MON + 4, percent: percent)
  end

  def heat(weeks: 4)
    RedmineCapacity::LoadHeatmap.new(@project, from: MON + 2, weeks: weeks)
  end

  def test_levels
    lv = RedmineCapacity::LoadHeatmap.method(:level)
    assert_equal [0, 1, 2, 3, 3, 4], [0, 49.9, 50, 80, 100, 100.1].map { |p| lv.call(p) }
  end

  def test_weeks_are_clamped_and_start_on_monday
    assert_equal MON, heat.weeks.first
    assert_equal 4, heat(weeks: 1).weeks.size
    assert_equal 26, heat(weeks: 99).weeks.size
  end

  def test_cell_sums_projects_of_the_same_person
    Member.create!(project_id: 3, user_id: 2, role_ids: [1]) unless User.find(2).member_of?(Project.find(3))
    alloc(1, 40)
    alloc(3, 70) # subproject of ecookbook
    h = heat
    user = User.find(2)
    c = h.cell(user, MON)
    assert_equal 110.0, c.percent
    assert_equal [['eCookbook Subproject 1', 70.0], ['eCookbook', 40.0]], c.breakdown
    assert_equal 0.0, h.cell(user, MON + 7).percent
  end

  def test_users_only_those_with_load
    alloc(1, 30)
    assert_equal [User.find(2)], heat.users
  end

  def test_other_projects_are_excluded
    alloc(2, 50) # not a child of project 1
    assert_empty heat.users
  end
end
