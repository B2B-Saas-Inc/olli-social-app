# frozen_string_literal: true

module Api
  module V1
    class ComposePromptsController < BaseController
      before_action :set_compose_prompt, only: %i[update destroy]

      # Skip policy_scope verification -- this controller uses authorize()
      # with a new record rather than policy_scope() for index authorization.
      skip_after_action :verify_policy_scoped, only: :index

      # GET /v1/workspaces/:workspace_id/compose_prompts
      # Returns system prompts + workspace prompts merged, ordered by position.
      # Optional: ?campaign_id=<uuid> to include campaign-specific prompts.
      def index
        authorize ComposePrompt.new(workspace: current_workspace), :index?

        prompts = ComposePrompt.system_prompts
                               .or(ComposePrompt.for_workspace(current_workspace.id))

        # The list above already holds the workspace's campaign prompts. A
        # campaign_id must not widen it: it may name another workspace's.
        prompts = prompts.general if params[:campaign_id].blank?

        prompts = prompts.by_position

        render_paginated(prompts, ComposePromptSerializer)
      end

      # POST /v1/workspaces/:workspace_id/compose_prompts
      def create
        authorize ComposePrompt.new(workspace: current_workspace), :create?

        prompt = ComposePrompt.new(compose_prompt_params)
        prompt.workspace = current_workspace
        prompt.created_by = current_user

        if prompt.save
          render_resource(prompt, ComposePromptSerializer, status: :created)
        else
          render_error("Validation failed", details: prompt.errors.full_messages)
        end
      end

      # PATCH /v1/workspaces/:workspace_id/compose_prompts/:id
      def update
        authorize @compose_prompt

        if @compose_prompt.update(compose_prompt_params)
          render_resource(@compose_prompt, ComposePromptSerializer)
        else
          render_error("Validation failed", details: @compose_prompt.errors.full_messages)
        end
      end

      # DELETE /v1/workspaces/:workspace_id/compose_prompts/:id
      def destroy
        authorize @compose_prompt
        @compose_prompt.destroy!
        render json: { message: "Compose prompt deleted successfully." }, status: :ok
      end

      private

      def set_compose_prompt
        @compose_prompt = ComposePrompt.find(params[:id])
      end

      def compose_prompt_params
        params.require(:compose_prompt).permit(
          :title, :category, :body, :instructions, :position, :campaign_id,
          variables: []
        )
      end
    end
  end
end
