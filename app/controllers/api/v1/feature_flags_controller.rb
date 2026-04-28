# frozen_string_literal: true

module Api
module V1
class FeatureFlagsController < BaseController
# GET /api/v1/workspaces/:workspace_id/feature_flags
def index
flags = FeatureFlagService.flags_for(
workspace: current_workspace,
user: current_user
)

    render json: {  
      data: flags.map do |flag_name, enabled|  
        {  
          id: flag_name,  
          type: "feature_flag",  
          attributes: {  
            name: flag_name,  
            enabled: enabled  
          }  
        }  
      end  
    }  
  end  
end  
end
end

