# frozen_string_literal: true

class SupportTicket < ApplicationRecord
include WorkspaceScoped
include Auditable

belongs_to :user

has_many :support_ticket_messages, dependent: :destroy

# Enums
enum :status, { open: 0, in_progress: 1, resolved: 2, closed: 3 }, prefix: true

# Validations
validates :subject, presence: true, length: { maximum: 255 }
validates :status, presence: true

# Scopes
scope :open_tickets, -> { where(status: [:open, :in_progress]) }
scope :closed_tickets, -> { where(status: [:resolved, :closed]) }
scope :by_status, ->(status) { where(status: status) }
scope :by_user, ->(user_id) { where(user_id: user_id) }
scope :recent, -> { order(created_at: :desc) }
end

