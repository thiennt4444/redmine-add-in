resources :projects, only: [] do
  get 'capacity', to: 'capacity#index', as: 'capacity'
  get 'capacity/export', to: 'capacity#export', as: 'capacity_export', defaults: { format: 'xlsx' }
  patch 'capacity/hours', to: 'capacity#update_hours', as: 'capacity_hours'
  resources :allocations, controller: 'capacity_allocations', except: [:show]
end
