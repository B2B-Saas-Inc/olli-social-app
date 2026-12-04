# frozen_string_literal: true

# Controller: AmplificationParticipantsController
# Manages amplification post participation.
# Authorized via the parent amplification post's policy.
module Api
  module V1
    class AmplificationParticipantsController < BaseController
      require_module :amplify

      before_action :set_post

      # Skip policy_scope - non-index actions only
      skip_after_action :verify_policy_scoped

      # POST /api/v1/workspaces/:workspace_id/amplification_posts/:amplification_post_id/participants
      # Joins the current user as a participant in the amplification post.
      def create
        authorize @post, :show?, policy_class: AmplificationPostPolicy
        service = AmplificationService.new(current_user, current_workspace)
        result = service.join_amplification(@post)

        if result[:success]
          PosthogService.capture(
            distinct_id: current_user.id,
            event: "amplification_joined",
            properties: { workspace_id: current_workspace.id, amplification_post_id: @post.id }
          )
          render json: { data: result[:participant], message: "Joined amplification." }, status: :created
        else
          render json: { error: { code: "unprocessable_entity", message: result[:error] } }, status: :unprocessable_content
        end
      end

      # DELETE /api/v1/workspaces/:workspace_id/amplification_posts/:amplification_post_id/participants/:id
      # Removes the current user from the amplification post.
      def destroy
        authorize @post, :show?, policy_class: AmplificationPostPolicy
        participant = @post.amplification_participants.find(params[:id])

        if participant.user == current_user || current_membership&.role_admin?
          participant.destroy!
          render json: { message: "Left amplification." }
        else
          render json: { error: { code: "forbidden", message: "Cannot remove other participants." } }, status: :forbidden
        end
      end

      private

      def set_post
        @post = current_workspace.amplification_posts.find(params[:amplification_post_id])
      end
    end
  end
end
