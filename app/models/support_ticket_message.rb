class SupportTicketMessage < ApplicationRecord
  belongs_to :support_ticket
  # The author's account may since have been deleted.
  belongs_to :user, optional: true
  validates :user, presence: true, on: :create

  # Validations
  validates :body, presence: true, length: { maximum: 10_000 }

  # Scopes
  scope :recent, -> { order(created_at: :asc) }

  # Delegate
  delegate :workspace, to: :support_ticket
end
