# frozen_string_literal: true

# Controller: OnboardingController
# Manages the workspace onboarding flow.
# Authorized via workspace membership.
module Api
  module V1
    class OnboardingController < BaseController
      skip_before_action :enforce_active_subscription

      # Skip policy_scope - onboarding is a singleton resource per user/workspace
      skip_after_action :verify_policy_scoped

      # GET /api/v1/workspaces/:workspace_id/onboarding
      # Returns the current user's onboarding state.
      def show
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        onboarding = find_or_initialize_onboarding
        sync_auto_completable_steps(onboarding)

        render json: {
          data: {
            id: onboarding.id,
            type: "onboarding_state",
            attributes: {
              steps: onboarding.steps,
              completed: onboarding.completed?,
              completed_at: onboarding.completed_at,
              updated_at: onboarding.updated_at
            }
          }
        }
      end

      # PATCH /api/v1/workspaces/:workspace_id/onboarding
      # Marks onboarding steps complete: one named in `step`, or a list in `steps`.
      def update
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy

        # Checked before anything is saved, so a refused request stores nothing.
        steps = requested_steps
        refusal = step_refusal(steps)
        return render_error(refusal, code: "VALIDATION_ERROR") if refusal

        onboarding = find_or_initialize_onboarding
        steps.each { |step| onboarding.complete_step!(step) }

        render json: {
          data: {
            id: onboarding.id,
            type: "onboarding_state",
            attributes: {
              steps: onboarding.steps,
              completed: onboarding.completed?,
              completed_at: onboarding.completed_at,
              updated_at: onboarding.updated_at
            }
          }
        }
      end

      private

      def requested_steps
        return [params[:step]] if params[:step].present?

        params[:steps].presence || []
      end

      # Why the requested steps cannot be completed, or nil if they all can.
      # OnboardingState stores whatever key it is given, and every stored key
      # counts toward progress.
      def step_refusal(steps)
        return "steps must be a list of onboarding step keys." unless steps.is_a?(Array)

        valid = OnboardingState::DEFAULT_STEPS
        return if steps.all? { |step| valid.key?(step) }

        "Unknown onboarding step. Valid steps are: #{valid.keys.join(", ")}."
      end

      def find_or_initialize_onboarding
        # Invited members didn't create the workspace themselves, so the
        # 'workspace_created' onboarding step should be pre-completed for them.
        # OnboardingService applies this rule when completing steps; we have
        # to apply it on first read too so GET / and PATCH / agree.
        OnboardingState.find_or_create_by!(user: current_user, workspace: current_workspace) do |state|
          state.steps = OnboardingState::DEFAULT_STEPS.merge("workspace_created" => true) if current_workspace.owner_id != current_user.id
        end
      end

      def sync_auto_completable_steps(onboarding)
        # Auto-complete integration steps if integrations exist
        return unless current_workspace.integrations.active_integrations.exists?

        onboarding.complete_step!("integration_connected") unless onboarding.step_completed?("integration_connected")
      end
    end
  end
end
