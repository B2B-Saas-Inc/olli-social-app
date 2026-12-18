# frozen_string_literal: true

# An offline eval of one version of a managed agent prompt: past briefs
# replayed with it and with the version the agents use now, and the two
# compared (see Agents::OfflineEval). A version reaches the agents only once
# an eval of it has passed, or a person has accepted it (see
# Agents::PromptGate).
class PromptEval < ApplicationRecord
  STATUSES = %w[running passed failed accepted errored].freeze
  APPROVED = %w[passed accepted].freeze

  belongs_to :started_by, class_name: "User", optional: true
  belongs_to :accepted_by, class_name: "User", optional: true

  validates :prompt_name, presence: true
  validates :version, numericality: { only_integer: true, greater_than: 0 }
  validates :status, inclusion: { in: STATUSES }

  scope :approved, -> { where(status: APPROVED) }
  scope :for_prompt, ->(name) { where(prompt_name: name) }

  def approved? = APPROVED.include?(status)
  def finished? = status != "running"

  # A person lets a version through although its eval failed.
  def accept!(by:)
    raise ArgumentError, "Only a failed eval can be accepted." unless status == "failed"

    update!(status: "accepted", accepted_by: by, accepted_at: Time.current)
  end
end
