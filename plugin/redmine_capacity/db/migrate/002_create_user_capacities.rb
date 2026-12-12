class CreateUserCapacities < ActiveRecord::Migration[6.1]
  def change
    create_table :user_capacities do |t|
      t.integer :user_id, null: false
      t.decimal :weekly_hours, precision: 5, scale: 2, null: false
      t.timestamps
    end
    add_index :user_capacities, :user_id, unique: true
  end
end
