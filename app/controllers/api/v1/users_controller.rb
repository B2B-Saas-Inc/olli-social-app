# frozen_string_literal: true

module Api
module V1
class UsersController < BaseController
# GET /api/v1/profile
def show
render_resource(current_user, UserSerializer)
end

  # PATCH /api/v1/profile  
  def update  
    if current_user.update(user_params)  
      render_resource(current_user, UserSerializer)  
    else  
      render json: {  
        error: {  
          code: "unprocessable_entity",  
          message: "Update failed.",  
          details: current_user.errors.full_messages  
        }  
      }, status: :unprocessable_entity  
    end  
  end

  # DELETE /api/v1/profile  
  def destroy  
    current_user.destroy!  
    render json: { message: "Account deleted successfully." }, status: :ok  
  end

  private

  def user_params
    params.require(:user).permit(:display_name, :photo_url, :job_title, :ai_instructions)
  end
end  
end
end

