# frozen_string_literal: true

# One credit in the points ledger (see Points::Ledger). Rows are never edited:
# a member's earned total is the sum of theirs.
class PointEntry < ApplicationRecord
  include WorkspaceScoped

  belongs_to :user
  belongs_to :source, polymorphic: true, optional: true

  validates :kind, inclusion: { in: Points::Ledger::KINDS }
  validates :key, presence: true

  scope :between, ->(range) { where(occurred_at: range) }
end
