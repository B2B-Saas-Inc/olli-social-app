# frozen_string_literal: true

module Api
  module V1
    module Admin
      class ComposePromptsController < BaseController
        before_action :require_superadmin!
        skip_before_action :set_current_workspace
        before_action :set_compose_prompt, only: [:update, :destroy]

        # GET /v1/admin/compose_prompts
        # Returns system prompts only.
        def index
          prompts = ComposePrompt.system_prompts.by_position

          render_paginated(prompts, ComposePromptSerializer)
        end

        # POST /v1/admin/compose_prompts
        def create
          prompt = ComposePrompt.new(compose_prompt_params)
          prompt.is_system = true
          prompt.created_by = current_user

          if prompt.save
            render_resource(prompt, ComposePromptSerializer, status: :created)
          else
            render_error("Validation failed", details: prompt.errors.full_messages)
          end
        end

        # PATCH /v1/admin/compose_prompts/:id
        def update
          if @compose_prompt.update(compose_prompt_params)
            render_resource(@compose_prompt, ComposePromptSerializer)
          else
            render_error("Validation failed", details: @compose_prompt.errors.full_messages)
          end
        end

        # DELETE /v1/admin/compose_prompts/:id
        def destroy
          @compose_prompt.destroy!
          render json: { message: "System compose prompt deleted successfully." }, status: :ok
        end

        private

        def set_compose_prompt
          @compose_prompt = ComposePrompt.system_prompts.find(params[:id])
        end

        def compose_prompt_params
          params.require(:compose_prompt).permit(
            :title, :category, :body, :instructions, :position,
            variables: []
          )
        end
      end
    end
  end
end
