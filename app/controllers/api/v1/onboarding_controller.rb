module Api
module V1
class OnboardingController < BaseController
# GET /api/v1/workspaces/:workspace_id/onboarding
def show
    onboarding = find_or_initialize_onboarding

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
end
end
end

