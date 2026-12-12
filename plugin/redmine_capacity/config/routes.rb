resources :projects, only: [] do
  get 'capacity', to: 'capacity#index', as: 'capacity'
end
