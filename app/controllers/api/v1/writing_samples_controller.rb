# frozen_string_literal: true

module Api
  module V1
    class WritingSamplesController < BaseController
      before_action :set_writing_sample, only: [:destroy]

      # Skip policy_scope verification -- this controller uses authorize()
      # with a new record rather than policy_scope() for index authorization.
      skip_after_action :verify_policy_scoped, only: :index

      # GET /v1/workspaces/:workspace_id/writing_samples
      # Returns current user's writing samples only.
      def index
        authorize WritingSample.new(workspace: current_workspace, user: current_user), :index?

        samples = WritingSample.for_user_in_workspace(current_user.id, current_workspace.id)
                               .order(created_at: :desc)

        render_paginated(samples, WritingSampleSerializer)
      end

      # POST /v1/workspaces/:workspace_id/writing_samples
      def create
        authorize WritingSample.new(workspace: current_workspace, user: current_user), :create?

        sample = WritingSample.new(writing_sample_params)
        sample.user = current_user
        sample.workspace = current_workspace

        if sample.save
          render_resource(sample, WritingSampleSerializer, status: :created)
        else
          render_error("Validation failed", details: sample.errors.full_messages)
        end
      end

      # DELETE /v1/workspaces/:workspace_id/writing_samples/:id
      def destroy
        authorize @writing_sample
        @writing_sample.destroy!
        render json: { message: "Writing sample deleted successfully." }, status: :ok
      end

      private

      def set_writing_sample
        @writing_sample = WritingSample.for_user_in_workspace(current_user.id, current_workspace.id)
                                       .find(params[:id])
      end

      def writing_sample_params
        params.require(:writing_sample).permit(:title, :content, :platform)
      end
    end
  end
end
