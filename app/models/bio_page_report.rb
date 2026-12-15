# frozen_string_literal: true

# Someone reporting a page from its footer. A superadmin reads these.
class BioPageReport < ApplicationRecord
  REASONS = %w[phishing scam impersonation malware illegal other].freeze

  belongs_to :bio_page

  validates :reason, inclusion: { in: REASONS }
  validates :details, length: { maximum: 1_000 }

  scope :unresolved, -> { where(resolved_at: nil) }
end
