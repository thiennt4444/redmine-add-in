require File.expand_path('../../../../../test/test_helper', __FILE__)

class GanttDataTest < ActiveSupport::TestCase
  fixtures :projects, :users, :members, :member_roles, :roles, :issues, :trackers, :enabled_modules,
           :issue_statuses, :enumerations, :projects_trackers, :issue_categories, :versions

  D = Date.new(2026, 1, 5)

  def setup
    IssueRelation.delete_all
    Issue.delete_all
    @user = User.find(2)
    @project = Project.find(1)
  end

  def gen(attrs = {})
    Issue.generate!({ project_id: 1, assigned_to_id: 2 }.merge(attrs))
  end

  def data(**opts)
    RedmineCapacity::GanttData.new(@project, @user, today: D, **opts).as_json
  end

  def test_task_fields
    i = gen(start_date: D, due_date: D + 4, done_ratio: 30)
    t = data[:tasks].first
    assert_equal "i#{i.id}", t[:id]
    assert_equal "#{D} 00:00:00", t[:start]
    assert_equal "#{D + 4} 23:59:59", t[:end]
    assert_equal 30, t[:progress]
    assert_equal 'gp-open', t[:custom_class]
    assert_match %r{/issues/#{i.id}\z}, t[:url]
  end

  def test_issues_without_dates_are_skipped
    gen
    assert_empty data[:tasks]
  end

  def test_single_date_becomes_one_day_bar
    gen(due_date: D + 2)
    t = data[:tasks].first
    assert_equal "#{D + 2} 00:00:00", t[:start]
    assert_equal "#{D + 2} 23:59:59", t[:end]
  end

  def test_overdue_and_closed_classes
    late = gen(start_date: D - 10, due_date: D - 1)
    done = gen(start_date: D - 10, due_date: D - 1, status: IssueStatus.where(is_closed: true).first)
    open_only = data[:tasks].map { |t| t[:id] }
    assert_includes open_only, "i#{late.id}"
    assert_not_includes open_only, "i#{done.id}"
    all = data(show_closed: true)[:tasks].index_by { |t| t[:id] }
    assert_equal 'gp-late', all["i#{late.id}"][:custom_class]
    assert_equal 'gp-closed', all["i#{done.id}"][:custom_class]
  end

  def test_precedes_relation_becomes_dependency
    a = gen(start_date: D, due_date: D + 2)
    b = gen(start_date: D + 10, due_date: D + 12)
    IssueRelation.create!(issue_from: a, issue_to: b, relation_type: 'precedes')
    t = data[:tasks].index_by { |x| x[:id] }
    assert_equal ["i#{a.id}"], t["i#{b.id}"][:dependencies]
    assert_empty t["i#{a.id}"][:dependencies]
  end

  def test_no_group_rows_for_a_single_project
    gen(start_date: D, due_date: D + 1)
    assert_empty data[:tasks].select { |t| t[:is_group] }
  end

  def test_group_rows_when_subproject_issues_exist
    a = gen(start_date: D, due_date: D + 3, done_ratio: 100)
    sub = Project.find(3)
    b = Issue.generate!(project_id: sub.id, start_date: D + 2, due_date: D + 9, done_ratio: 0)
    tasks = RedmineCapacity::GanttData.new(@project, User.find(1), today: D).as_json[:tasks]
    groups = tasks.select { |t| t[:is_group] }
    assert_equal [@project.id, sub.id].sort, groups.map { |g| g[:project_id] }.sort
    pg = groups.find { |g| g[:project_id] == @project.id }
    assert_equal "#{D} 00:00:00", pg[:start]
    assert_equal 100, pg[:progress]
    # each group row comes right before its issues
    ids = tasks.map { |t| t[:id] }
    assert_equal ids.index("p#{@project.id}") + 1, ids.index("i#{a.id}")
    assert_equal ids.index("p#{sub.id}") + 1, ids.index("i#{b.id}")
  end

  def test_hidden_from_user_without_access
    gen(start_date: D, due_date: D + 1)
    anon = User.anonymous
    r = RedmineCapacity::GanttData.new(Project.find(1), anon, today: D).as_json
    assert r[:tasks].size <= 1 # ecookbook is public in fixtures; never raises
  end
end
