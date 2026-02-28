# frozen_string_literal: true

module Api
  module V1
    class AmplificationParticipantsController < BaseController
      before_action :set_post

      # POST /api/v1/workspaces/:workspace_id/amplification_posts/:amplification_post_id/participants
      def create
        service = AmplificationService.new(current_user, current_workspace)
        result = service.join_amplification(@post)

        if result[:success]
          PosthogService.capture(
            distinct_id: current_user.id,
            event: "amplification_joined",
            properties: {
              workspace_id: current_workspace.id,
              amplification_post_id: @post.id,
              platform: @post.platform
            }
          )

          render json: {
            data: AmplificationParticipantSerializer.new(
              result[:participant]
            ).serializable_hash[:data],
            message: "Successfully joined amplification."
          }, status: :created
        else
          render json: {
            error: {
              code: "unprocessable_entity",
              message: result[:error]
            }
          }, status: :unprocessable_entity
        end
      end

      # DELETE /api/v1/workspaces/:workspace_id/amplification_posts/:amplification_post_id/participants/:id
      def destroy
        service = AmplificationService.new(current_user, current_workspace)
        result = service.leave_amplification(@post)

        if result[:success]
          render json: { message: "Successfully left amplification." }, status: :ok
        else
          render json: {
            error: {
              code: "not_found",
              message: result[:error]
            }
          }, status: :not_found
        end
      end

      private

      def set_post
        @post = current_workspace.amplification_posts.find(params[:amplification_post_id])
      end
    end
  end
end
