require_relative 'lib/redmine_capacity'

Redmine::Plugin.register :redmine_capacity do
  name 'Redmine Capacity & Gantt'
  author 'Team'
  description 'Weekly capacity per person (Excel export) and an interactive Gantt chart'
  version '0.1.0'
  requires_redmine version_or_higher: '5.0'

  settings default: { 'weekly_hours' => '40', 'holidays' => '', 'divisions' => '', 'status_map' => '' }, partial: 'settings/capacity'

  project_module :capacity do
    permission :view_capacity, { capacity: [:index, :export], capacity_allocations: [:index] }, read: true
    permission :view_gantt_plus, { gantt_plus: [:index, :data] }, read: true
    permission :edit_gantt_plus, { gantt_plus: [:update_issue] }, require: :loggedin
    permission :manage_capacity, { capacity: [:update_hours],
                                   capacity_allocations: [:new, :create, :edit, :update, :destroy] }
  end
  menu :project_menu, :gantt_plus, { controller: 'gantt_plus', action: 'index' },
       caption: :label_gantt_plus, after: :gantt, param: :project_id
  menu :project_menu, :capacity, { controller: 'capacity', action: 'index' },
       caption: :label_capacity, after: :gantt, param: :project_id
end
