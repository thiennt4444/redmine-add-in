require File.expand_path('../../../../../test/test_helper', __FILE__)

class ResourceAllocationTest < ActiveSupport::TestCase
  fixtures :projects, :users, :members, :member_roles, :roles, :issues, :trackers,
           :issue_statuses, :enumerations, :projects_trackers

  def build(attrs = {})
    ResourceAllocation.new({ user_id: 2, project_id: 1, start_date: Date.new(2026, 1, 5),
                             end_date: Date.new(2026, 1, 9), percent: 50 }.merge(attrs))
  end

  def test_valid
    assert build.valid?, build.errors.full_messages.inspect
  end

  def test_percent_range
    assert_not build(percent: 0).valid?
    assert_not build(percent: 101).valid?
    assert build(percent: 100).valid?
  end

  def test_end_before_start
    assert_not build(end_date: Date.new(2026, 1, 1)).valid?
  end

  def test_user_must_be_member
    assert_not build(user_id: 4, project_id: 1).valid? unless User.find(4).member_of?(Project.find(1))
  end

  def test_issue_must_belong_to_project
    other = Issue.where.not(project_id: 1).first
    assert_not build(issue_id: other.id).valid?
  end

  def test_overlapping_scope
    a = build.tap(&:save!)
    assert_includes ResourceAllocation.overlapping(Date.new(2026, 1, 9), Date.new(2026, 1, 12)), a
    assert_not_includes ResourceAllocation.overlapping(Date.new(2026, 1, 10), Date.new(2026, 1, 12)), a
  end
end

class UserCapacityTest < ActiveSupport::TestCase
  fixtures :users

  def test_default_from_setting
    assert_equal 40.0, UserCapacity.hours_for(User.find(2))
  end

  def test_override
    UserCapacity.create!(user_id: 2, weekly_hours: 32)
    assert_equal 32.0, UserCapacity.hours_for(User.find(2))
  end

  def test_invalid_hours
    assert_not UserCapacity.new(user_id: 2, weekly_hours: 0).valid?
    assert_not UserCapacity.new(user_id: 2, weekly_hours: 100).valid?
  end
end
