module Api
module V1
module Admin
class FeatureFlagsController < BaseController
before_action :require_superadmin!
skip_before_action :set_current_workspace

    # GET /api/v1/admin/feature_flags  
    def index  
      features = Flipper.features.map do |feature|  
        {  
          id: feature.name,  
          type: "feature_flag",  
          attributes: {  
            name: feature.name,  
            enabled: feature.enabled?,  
            gate_values: feature.gate_values  
          }  
        }  
      end

      render json: { data: features }  
    end

    # POST /api/v1/admin/feature_flags  
    def create  
      flag_name = params[:name]  
      Flipper.enable(flag_name)  
      render json: {  
        data: { id: flag_name, type: "feature_flag", attributes: { name: flag_name, enabled: true } },  
        message: "Feature flag created and enabled."  
      }, status: :created  
    end

    # PATCH /api/v1/admin/feature_flags/:id  
    def update  
      flag_name = params[:id]  
      if params[:enabled]  
        Flipper.enable(flag_name)  
      else  
        Flipper.disable(flag_name)  
      end  
      render json: {  
        data: { id: flag_name, type: "feature_flag", attributes: { name: flag_name, enabled: params[:enabled] } }  
      }  
    end

    # DELETE /api/v1/admin/feature_flags/:id  
    def destroy  
      Flipper.remove(params[:id])  
      render json: { message: "Feature flag removed." }, status: :ok  
    end  
  end  
end  
end
end

