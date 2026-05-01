class OnboardingState < ApplicationRecord
  include WorkspaceScoped

  belongs_to :user

  DEFAULT_STEPS = {
    "profile_complete" => false,
    "workspace_created" => false,
    "first_member_invited" => false,
    "first_campaign_created" => false,
    "integration_connected" => false
  }.freeze

  # Validations
  validates :user_id, uniqueness: { scope: :workspace_id }

  # Callbacks
  before_create :initialize_steps

  # Methods
  def step_completed?(step_key)
    steps.fetch(step_key.to_s, false)
  end

  def complete_step!(step_key)
    steps[step_key.to_s] = true
    check_completion!
    save!
  end

  def completed?
    completed_at.present?
  end

  def progress_percentage
    return 100 if completed?

    total = steps.keys.length
    return 0 if total.zero?

    completed_count = steps.values.count(true)
    ((completed_count.to_f / total) * 100).round
  end

  private

  def initialize_steps
    self.steps = DEFAULT_STEPS.dup if steps.blank?
  end

  def check_completion!
    return unless steps.values.all?(true) && completed_at.nil?

    self.completed_at = Time.current
  end
end
