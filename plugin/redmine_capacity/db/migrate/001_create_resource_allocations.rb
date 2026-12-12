class CreateResourceAllocations < ActiveRecord::Migration[6.1]
  def change
    create_table :resource_allocations do |t|
      t.integer :user_id, null: false
      t.integer :project_id, null: false
      t.integer :issue_id
      t.date :start_date, null: false
      t.date :end_date, null: false
      t.integer :percent, null: false
      t.timestamps
    end
    add_index :resource_allocations, [:user_id, :start_date, :end_date], name: 'idx_alloc_user_dates'
    add_index :resource_allocations, :project_id
    add_index :resource_allocations, :issue_id
  end
end
