module Api
module V1
class OnboardingController < BaseController
# GET /api/v1/workspaces/:workspace_id/onboarding
def show
onboarding = OnboardingState.find_or_create_by!(
user: current_user,
workspace: current_workspace
)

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
    onboarding = OnboardingState.find_or_create_by!(  
      user: current_user,  
      workspace: current_workspace  
    )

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
end  
end
end

