# frozen_string_literal: true

class SupportTicketMessage < ApplicationRecord
belongs_to :support_ticket
belongs_to :user

# Validations
validates :body, presence: true, length: { maximum: 10_000 }

# Scopes
scope :recent, -> { order(created_at: :asc) }

# Delegate
delegate :workspace, to: :support_ticket
end

