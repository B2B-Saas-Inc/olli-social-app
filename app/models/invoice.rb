# frozen_string_literal: true

class Invoice < ApplicationRecord
include WorkspaceScoped
include Auditable

# Enums
enum :status, { draft: 0, open: 1, paid: 2, void: 3, uncollectible: 4 }, prefix: true

# Validations
validates :amount_cents, numericality: { greater_than_or_equal_to: 0 }

# Scopes
scope :paid, -> { where(status: :paid) }
scope :unpaid, -> { where(status: [:draft, :open]) }
scope :recent, -> { order(created_at: :desc) }

# Methods
def amount_dollars
amount_cents / 100.0
end
end

