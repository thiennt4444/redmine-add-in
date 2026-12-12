class ResourceAllocation < ApplicationRecord
  belongs_to :user
  belongs_to :project
  belongs_to :issue, optional: true

  validates :user_id, :project_id, :start_date, :end_date, presence: true
  validates :percent, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: 100 }
  validate :end_not_before_start
  validate :issue_in_project
  validate :user_is_member

  scope :overlapping, ->(from, to) { where('start_date <= ? AND end_date >= ?', to, from) }

  private

  def end_not_before_start
    return if start_date.blank? || end_date.blank?
    errors.add(:end_date, :greater_than_start_date) if end_date < start_date
  end

  def issue_in_project
    return if issue.nil? || issue.project_id == project_id
    errors.add(:issue_id, :invalid)
  end

  def user_is_member
    return if user.nil? || project.nil?
    errors.add(:user_id, :invalid) unless user.member_of?(project)
  end
end
