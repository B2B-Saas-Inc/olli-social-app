# frozen_string_literal: true

# One run of one agent (see Agents::Base). A run started by another agent
# points at it through parent_run, and shares its PostHog trace.
class AgentRun < ApplicationRecord
  STATUSES = %w[queued running succeeded failed halted].freeze
  # "eval": a past brief replayed by an offline eval (Agents::OfflineEval).
  TRIGGERS = %w[user schedule event agent eval].freeze

  belongs_to :workspace
  belongs_to :user, optional: true
  belongs_to :parent_run, class_name: "AgentRun", optional: true
  has_many :drafts, dependent: :nullify
  has_many :child_runs, class_name: "AgentRun", foreign_key: :parent_run_id, inverse_of: :parent_run,
                        dependent: :nullify

  validates :agent, :trace_id, :span_id, presence: true
  validates :status, inclusion: { in: STATUSES }
  validates :trigger, inclusion: { in: TRIGGERS }

  scope :since, ->(time) { where(created_at: time..) }

  # What every run, or every run in the workspace, has cost since +time+. A
  # workspace isn't charged for offline evals that replay its briefs.
  def self.spent_usd(since:, workspace: nil)
    scope = since(since)
    scope = scope.where(workspace: workspace).where.not(trigger: "eval") if workspace
    scope.sum(:cost_usd).to_d
  end

  FINISHED = %w[succeeded failed halted].freeze

  def finished?
    FINISHED.include?(status)
  end

  def duration
    started_at && finished_at && (finished_at - started_at)
  end
end
