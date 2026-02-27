module Api
module V1
module Admin
class UsersController < BaseController
before_action :require_superadmin!
before_action :set_user, only: [:show, :update, :destroy]
skip_before_action :set_current_workspace

    # GET /api/v1/admin/users  
    def index  
      users = User.all

      users = users.search_by_email(params[:q]) if params[:q].present?  
      users = users.superadmins if params[:superadmin] == "true"

      users = users.order(created_at: :desc)

      render_paginated(users, UserSerializer)  
    end

    # GET /api/v1/admin/users/:id  
    def show  
      render_resource(@user, UserSerializer)  
    end

    # PATCH /api/v1/admin/users/:id  
    def update  
      if @user.update(admin_user_params)  
        render_resource(@user, UserSerializer)  
      else  
        render json: {  
          error: {  
            code: "unprocessable_entity",  
            message: "Update failed.",  
            details: @user.errors.full_messages  
          }  
        }, status: :unprocessable_entity  
      end  
    end

    # DELETE /api/v1/admin/users/:id  
    def destroy  
      if @user == current_user  
        return render_error("Cannot delete your own account via admin.", status: :forbidden)  
      end

      @user.destroy!  
      render json: { message: "User deleted by admin." }, status: :ok  
    end

    private

    def set_user  
      @user = User.find(params[:id])  
    end

    def admin_user_params  
      params.require(:user).permit(:display_name, :superadmin, :email)  
    end  
  end  
end  
end
end

