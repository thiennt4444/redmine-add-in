class UserCapacity < ApplicationRecord
  belongs_to :user
  validates :user_id, presence: true, uniqueness: true
  validates :weekly_hours, numericality: { greater_than: 0, less_than_or_equal_to: 80 }

  def self.hours_for(user)
    rec = find_by(user_id: user.id)
    (rec ? rec.weekly_hours : (Setting.plugin_redmine_capacity['weekly_hours'] || 40)).to_f
  end
end
