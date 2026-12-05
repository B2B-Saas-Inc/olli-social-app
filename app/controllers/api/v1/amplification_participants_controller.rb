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
      # Removes a participant: yourself, or anyone if you are a workspace admin.
      # :id is a participation id or the participating user's id.
      def destroy
        authorize @post, :show?, policy_class: AmplificationPostPolicy
        participant = find_participant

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

      # The post serializer lists participants by user id, while the show response's
      # `included` block and the join response give the participation id. A user has
      # at most one participation per post, so either one names a single row.
      def find_participant
        participations = @post.amplification_participants
        participations.find_by(id: params[:id]) || participations.find_by!(user_id: params[:id])
      end
    end
  end
end
