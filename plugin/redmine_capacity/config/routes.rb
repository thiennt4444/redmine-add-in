resources :projects, only: [] do
  get 'capacity', to: 'capacity#index', as: 'capacity'
  get 'capacity/export', to: 'capacity#export', as: 'capacity_export', defaults: { format: 'xlsx' }
  get 'gantt_plus', to: 'gantt_plus#index', as: 'gantt_plus'
  get 'gantt_plus/data', to: 'gantt_plus#data', as: 'gantt_plus_data'
  patch 'gantt_plus/issues/:id', to: 'gantt_plus#update_issue', as: 'gantt_plus_issue'
  patch 'capacity/hours', to: 'capacity#update_hours', as: 'capacity_hours'
  resources :allocations, controller: 'capacity_allocations', except: [:show]
end
