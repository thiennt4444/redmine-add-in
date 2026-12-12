require File.expand_path('../../../../../test/test_helper', __FILE__)

class WeeklyCalculatorTest < ActiveSupport::TestCase
  fixtures :projects, :users, :members, :member_roles, :roles, :issues, :trackers,
           :issue_statuses, :enumerations, :projects_trackers, :issue_categories, :versions

  MON = Date.new(2026, 1, 5) # Monday

  def setup
    Setting.non_working_week_days = %w[6 7]
    Setting.plugin_redmine_capacity = { 'weekly_hours' => '40', 'holidays' => '' }
    ResourceAllocation.delete_all
    UserCapacity.delete_all
    Issue.where(project_id: 1).update_all(estimated_hours: nil)
  end

  def calc(from = MON, to = MON + 13, today: MON)
    RedmineCapacity::WeeklyCalculator.new([1], from, to, today: today)
  end

  def alloc(attrs = {})
    ResourceAllocation.create!({ user_id: 2, project_id: 1, start_date: MON, end_date: MON + 4, percent: 50 }.merge(attrs))
  end

  def issue(attrs = {})
    Issue.generate!({ project_id: 1, assigned_to_id: 2 }.merge(attrs))
  end

  def test_working_days_skips_weekend
    assert_equal 5, calc.working_days(MON, MON + 6)
  end

  def test_full_week_allocation
    alloc
    assert_equal 50.0, calc.totals[[2, MON]]
  end

  def test_partial_week_is_prorated
    alloc(end_date: MON + 1, percent: 100) # 2 of 5 days
    assert_equal 40.0, calc.totals[[2, MON]]
  end

  def test_allocation_spanning_two_weeks
    alloc(end_date: MON + 11, percent: 100)
    t = calc.totals
    assert_equal 100.0, t[[2, MON]]
    assert_equal 100.0, t[[2, MON + 7]]
  end

  def test_overlapping_allocations_sum
    alloc
    alloc(percent: 70)
    assert_equal 120.0, calc.totals[[2, MON]]
  end

  def test_holiday_reduces_days
    Setting.plugin_redmine_capacity = { 'weekly_hours' => '40', 'holidays' => (MON + 1).to_s }
    alloc(end_date: MON + 1, percent: 100) # only Monday works: 1 of 4 days
    assert_equal 25.0, calc.totals[[2, MON]]
  end

  def test_issue_hours_spread_over_working_days
    issue(start_date: MON, due_date: MON + 11, estimated_hours: 40)
    # 10 working days, 4h/day -> 20h per week -> 50% of 40h
    t = calc.totals
    assert_equal 50.0, t[[2, MON]]
    assert_equal 50.0, t[[2, MON + 7]]
  end

  def test_user_weekly_hours_override
    UserCapacity.create!(user_id: 2, weekly_hours: 20)
    issue(start_date: MON, due_date: MON + 4, estimated_hours: 20)
    assert_equal 100.0, calc.totals[[2, MON]]
  end

  def test_allocation_overrides_issue_estimate
    i = issue(start_date: MON, due_date: MON + 4, estimated_hours: 40)
    alloc(issue_id: i.id, percent: 25)
    assert_equal 25.0, calc.totals[[2, MON]]
  end

  def test_issue_without_dates_or_estimate_ignored
    issue(estimated_hours: 40)
    issue(start_date: MON, due_date: MON + 4)
    assert_empty calc.entries
  end

  def test_closed_issue_ignored
    closed = IssueStatus.where(is_closed: true).first
    issue(start_date: MON, due_date: MON + 4, estimated_hours: 40, status: closed)
    assert_empty calc.entries
  end

  def test_done_ratio_reduces_load
    issue(start_date: MON, due_date: MON + 4, estimated_hours: 40, done_ratio: 50)
    assert_equal 50.0, calc.totals[[2, MON]] # 20h left of 40h week
  end

  def test_fully_done_open_issue_has_no_load
    issue(start_date: MON, due_date: MON + 4, estimated_hours: 40, done_ratio: 100)
    assert_empty calc.entries
  end

  def test_remaining_work_starts_today
    issue(start_date: MON, due_date: MON + 11, estimated_hours: 40, done_ratio: 50)
    t = calc(today: MON + 7).totals # 20h left over week 2 only
    assert_equal 0.0, t[[2, MON]]
    assert_equal 50.0, t[[2, MON + 7]]
  end

  def test_overdue_issue_counts_in_current_week
    issue(start_date: MON, due_date: MON + 1, estimated_hours: 20, done_ratio: 0)
    t = calc(today: MON + 7).totals
    assert_equal 0.0, t[[2, MON]]
    assert_equal 50.0, t[[2, MON + 7]] # 20h on Monday only -> 20h in week
  end

  def test_project_allocation_replaces_issue_load_in_covered_weeks
    issue(start_date: MON, due_date: MON + 11, estimated_hours: 40) # 50% in each of two weeks
    alloc(percent: 30) # whole project, week 1 only
    t = calc.totals
    assert_equal 30.0, t[[2, MON]]
    assert_equal 50.0, t[[2, MON + 7]] # week 2 not covered: issue load still counts
  end

  def test_issue_allocation_does_not_replace_other_issues
    a = issue(start_date: MON, due_date: MON + 4, estimated_hours: 20) # 50%
    b = issue(start_date: MON, due_date: MON + 4, estimated_hours: 20) # 50%
    alloc(issue_id: a.id, percent: 10)
    assert_equal 60.0, calc.totals[[2, MON]] # 10 (issue a) + 50 (issue b)
  end

  def test_project_allocation_only_replaces_same_user_and_project
    other = User.find(3)
    Member.create!(project_id: 1, user_id: 3, role_ids: [1]) unless other.member_of?(Project.find(1))
    issue(start_date: MON, due_date: MON + 4, estimated_hours: 20, assigned_to_id: 3) # 50% for user 3
    alloc(percent: 30) # user 2
    t = calc.totals
    assert_equal 30.0, t[[2, MON]]
    assert_equal 50.0, t[[3, MON]]
  end
end
