# frozen_string_literal: true

module Api
module V1
class OnboardingController < BaseController
  # Onboarding must be accessible without an active subscription
  # so new users can complete their setup flow.
  skip_before_action :enforce_active_subscription

  # GET /api/v1/workspaces/:workspace_id/onboarding
  def show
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
          progress_percentage: onboarding.progress_percentage  
        }  
      }  
    }  
  end

  # PATCH /api/v1/workspaces/:workspace_id/onboarding
  def update
    onboarding = find_or_initialize_onboarding

    result = OnboardingService.new(current_user, current_workspace)  
                              .complete_step(params[:step])

    if result[:success]  
      render json: {  
        data: {  
          id: onboarding.reload.id,  
          type: "onboarding_state",  
          attributes: {  
            steps: onboarding.steps,  
            completed: onboarding.completed?,  
            completed_at: onboarding.completed_at,  
            progress_percentage: onboarding.progress_percentage  
          }  
        },  
        message: result[:message]  
      }  
    else  
      render_error(result[:error])  
    end  
  end  
  private

  def find_or_initialize_onboarding
    OnboardingState.find_or_create_by!(user: current_user, workspace: current_workspace) do |state|
      unless current_workspace.owner_id == current_user.id
        state.steps = OnboardingState::DEFAULT_STEPS.merge("workspace_created" => true)
      end
    end
  end

  def sync_auto_completable_steps(state)
    changed = false

    unless state.step_completed?("workspace_created")
      state.steps["workspace_created"] = true
      changed = true
    end

    unless state.step_completed?("profile_complete")
      if current_user.display_name.present?
        state.steps["profile_complete"] = true
        changed = true
      end
    end

    unless state.step_completed?("first_member_invited")
      if current_workspace.workspace_memberships.active_members.where.not(user_id: current_user.id).exists?
        state.steps["first_member_invited"] = true
        changed = true
      end
    end

    unless state.step_completed?("first_campaign_created")
      if current_workspace.campaigns.exists?
        state.steps["first_campaign_created"] = true
        changed = true
      end
    end

    unless state.step_completed?("integration_connected")
      if current_workspace.integrations.where(status: :active, user: current_user).exists?
        state.steps["integration_connected"] = true
        changed = true
      end
    end

    return unless changed

    state.completed_at = Time.current if state.steps.values.all?(true) && state.completed_at.nil?
    state.save!
  end
end
end
end
