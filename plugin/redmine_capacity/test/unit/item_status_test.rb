require File.expand_path('../../../../../test/test_helper', __FILE__)

class ItemStatusTest < ActiveSupport::TestCase
  fixtures :projects, :users, :members, :member_roles, :roles, :issues, :trackers,
           :issue_statuses, :enumerations, :projects_trackers, :issue_categories, :versions

  MON = Date.new(2026, 1, 5)

  def setup
    Issue.where(project_id: 1).delete_all
    Journal.delete_all
  end

  def make_issue(attrs = {})
    i = Issue.generate!({ project_id: 1, assigned_to_id: 2, status_id: 1 }.merge(attrs))
    i.update_columns(created_on: (MON - 14).to_time)
    i
  end

  def change_status(issue, from, to, at)
    j = Journal.create!(journalized: issue, user_id: 2, created_on: at.to_time + 12.hours)
    JournalDetail.create!(journal: j, property: 'attr', prop_key: 'status_id', old_value: from.to_s, value: to.to_s)
  end

  def st(today = MON + 9)
    RedmineCapacity::ItemStatus.new(today: today, status_map: '')
  end

  def test_weekly_status_follows_history
    i = make_issue
    change_status(i, 1, 2, MON + 2)
    i.update_columns(status_id: 2)
    s = st.weekly_states(1, i.id, [MON - 7, MON, MON + 7, MON + 14])
    assert_equal 'Mới tiếp nhận', s[MON - 7]
    assert_equal 'Lập trình', s[MON]
    assert_equal 'Lập trình', s[MON + 7]
    assert_equal '', s[MON + 14] # future week
  end

  def test_custom_status_map
    i = make_issue(status_id: 3)
    map = RedmineCapacity::ItemStatus.new(today: MON + 9, status_map: "Resolved = Sẵn sàng triển khai\n")
    assert_equal 'Sẵn sàng triển khai', map.weekly_states(1, i.id, [MON])[MON]
  end

  def test_project_level_all_closed_is_done
    make_issue(status_id: 5)
    assert_equal 'Hoàn thành', st.weekly_states(1, nil, [MON])[MON]
  end

  def test_project_level_blank_before_first_issue
    make_issue
    assert_equal '', st.weekly_states(1, nil, [MON - 28])[MON - 28]
  end

  def test_progress_late_when_overdue
    i = make_issue(start_date: MON, due_date: MON + 2)
    assert_equal 'Trễ tiến độ', st.progress(1, i.id)
  end

  def test_progress_early_and_risk
    early = make_issue(start_date: MON, due_date: MON + 20, done_ratio: 90)
    assert_equal 'Sớm tiến độ', st(MON + 5).progress(1, early.id)
    late = make_issue(start_date: MON, due_date: MON + 20, done_ratio: 0)
    assert_equal 'Nguy cơ', st(MON + 15).progress(1, late.id)
  end

  def test_progress_on_track_without_dates
    i = make_issue
    assert_equal 'Đúng tiến độ', st.progress(1, i.id)
  end
end
