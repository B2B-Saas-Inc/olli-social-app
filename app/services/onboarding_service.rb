class OnboardingService
  attr_reader :user, :workspace

  def initialize(user, workspace)
    @user = user
    @workspace = workspace
  end

  def complete_step(step_key)
    return { success: false, error: "Step key is required." } if step_key.blank?

    onboarding = OnboardingState.find_or_create_by!(user: user, workspace: workspace) do |state|
      state.steps = OnboardingState::DEFAULT_STEPS.merge("workspace_created" => true) unless workspace.owner_id == user.id
    end

    return { success: false, error: "Unknown onboarding step: #{step_key}" } unless onboarding.steps.key?(step_key.to_s)

    return { success: true, message: "Step already completed." } if onboarding.step_completed?(step_key)

    onboarding.complete_step!(step_key)

    message = if onboarding.completed?
                "Onboarding complete! All steps finished."
              else
                "Step '#{step_key}' completed. #{onboarding.progress_percentage}% done."
              end

    { success: true, message: message }
  end

  def reset!
    onboarding = OnboardingState.find_by(user: user, workspace: workspace)
    return { success: false, error: "No onboarding state found." } unless onboarding

    onboarding.update!(
      steps: OnboardingState::DEFAULT_STEPS.dup,
      completed_at: nil
    )

    { success: true, message: "Onboarding reset." }
  end
end
