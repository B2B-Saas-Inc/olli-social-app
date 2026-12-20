# frozen_string_literal: true

module Api
  module V1
    # Starts a Studio template without a screenshot: designed by Olli from a
    # description, as a blank canvas to build in the editor, or brought in
    # from a Figma frame. Studio::TemplateStart does the work and says why it
    # will not. Team plan and up, behind the studio module flag.
    class StudioTemplateStartsController < BaseController
      include StudioRefusals

      require_module :studio
      require_feature :studio

      before_action :authorize_start

      # POST /v1/workspaces/:workspace_id/studio/templates/generate
      # { prompt, name?, size? ("1:1", "4:5", "9:16" or "16:9") }. One AI
      # request; the template is "extracting" until the design is ready.
      def generate
        render_started starter.from_prompt(prompt: params[:prompt], name: params[:name], size: params[:size])
      end

      # POST /v1/workspaces/:workspace_id/studio/templates/blank
      # { name?, size? }. Ready at once, with one headline to start from.
      def blank
        render_started starter.blank(name: params[:name], size: params[:size])
      end

      # POST /v1/workspaces/:workspace_id/studio/templates/figma
      # { url, name? }: a link to one frame. Read with the person's own Figma
      # sign-in (see Integrations::FigmaController); no AI request.
      def figma
        render_started starter.from_figma(url: params[:url], name: params[:name])
      end

      private

      def authorize_start
        authorize StudioTemplate.new(workspace: current_workspace, created_by: current_user), :create?
      end

      def starter
        ::Studio::TemplateStart.new(workspace: current_workspace, user: current_user)
      end

      def render_started(template)
        render_resource(template, StudioTemplateSerializer, status: :created, params: { detail: true })
      end
    end
  end
end
