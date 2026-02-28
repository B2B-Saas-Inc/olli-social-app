module Api
  module V1
    class ApiKeysController < BaseController
      # GET /api/v1/profile/api_keys
      def index
        keys = current_user.api_keys.order(created_at: :desc)
        render json: { data: ApiKeySerializer.new(keys).serializable_hash[:data] }
      end

      # POST /api/v1/profile/api_keys
      def create
        result = ApiKey.generate_for(current_user, name: params.require(:name))
        render json: {
          data: ApiKeySerializer.new(result[:api_key]).serializable_hash[:data],
          token: result[:token]
        }, status: :created
      rescue ActionController::ParameterMissing
        render_error("Name is required", status: :unprocessable_entity, code: "bad_request")
      rescue ActiveRecord::RecordInvalid => e
        render_error(e.record.errors.full_messages.join(", "), status: :unprocessable_entity, code: "unprocessable_entity")
      end

      # DELETE /api/v1/profile/api_keys/:id
      def destroy
        key = current_user.api_keys.find(params[:id])
        key.destroy!
        head :no_content
      end
    end
  end
end
