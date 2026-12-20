# frozen_string_literal: true

module Api
  module V1
    # Images made from a Studio template. The browser draws a JPEG of each size,
    # which every network takes; this keeps them in the Library as one stack
    # and, when asked, opens it in Compose as a draft. PNGs are still taken
    # from pages loaded before JPEG export. A caller with no canvas (the MCP
    # server, a script) has the server draw them instead: see #draw.
    class StudioRendersController < BaseController
      include StudioUploads

      require_module :studio
      require_feature :studio

      MAX_BYTES = 20.megabytes
      TYPES = %w[image/jpeg image/png].freeze

      before_action :set_template

      # GET /v1/workspaces/:workspace_id/studio/templates/:template_id/renders
      def index
        authorize @template, :show?
        renders = policy_scope(@template.studio_renders, policy_scope_class: StudioTemplatePolicy::Scope)
                  .includes(asset: { file_attachment: :blob }).order(created_at: :desc)
        render_paginated(renders, StudioRenderSerializer)
      end

      # POST /v1/workspaces/:workspace_id/studio/templates/:template_id/renders
      # Multipart: files[] (JPEGs or PNGs: the template's own size first, then any of the
      # other standard shapes; a single file may come as file), values (JSON),
      # caption, compose ("true" for a draft), feed_item_id (the RSS item it was
      # filled from: its link goes in the draft).
      def create
        authorize @template, :render?
        return render_error("This template is not ready yet.", code: "NOT_READY") unless @template.ready?

        files = params[:files].present? ? Array(params[:files]) : [params[:file]]
        files.each do |file|
          if (refusal = image_refusal(file, TYPES, MAX_BYTES))
            return render_error(refusal, code: "INVALID_IMAGE")
          end
        end

        compose = ActiveModel::Type::Boolean.new.cast(params[:compose])
        caption = params[:caption].to_s
        return render_error("Write the post text before opening it in Compose.", code: "CAPTION_REQUIRED") if compose && caption.blank?

        feed_item = current_workspace.rss_feed_items.find(params[:feed_item_id]) if params[:feed_item_id].present?
        result = ::Studio::RenderSaver.new(template: @template, user: current_user)
                                      .save!(files: files, values: values_param, caption: caption, compose: compose,
                                             feed_item: feed_item)
        render_saved(result)
      end

      # POST /v1/workspaces/:workspace_id/studio/templates/:template_id/renders/draw
      # { values?, caption?, compose? }: the server draws the template's own
      # size and the other standard shapes with these values (a field left out
      # keeps the template's sample content) and saves them as #create does.
      def draw
        authorize @template, :render?
        return render_error("This template is not ready yet.", code: "NOT_READY") unless @template.ready?

        compose = ActiveModel::Type::Boolean.new.cast(params[:compose])
        caption = params[:caption].to_s
        feed_item = ::Studio::Draw.feed_item(current_workspace, params[:feed_item_id], feed_id: params[:feed_id])
        authorize feed_item, :show? if feed_item
        if compose && caption.blank? && feed_item.nil?
          return render_error("Write the post text before opening it in Compose.", code: "CAPTION_REQUIRED")
        end

        result = ::Studio::Draw.new(template: @template, user: current_user)
                               .call(values: values_param, caption: caption, compose: compose, feed_item: feed_item)
        render_saved(result)
      end

      rescue_from ::Studio::RenderSaver::Refused do |error|
        render_error(error.message, code: "INVALID_SIZE")
      end
      rescue_from ::Studio::TemplateSchema::Invalid do |error|
        render_error(error.message, code: "INVALID_TEMPLATE")
      end

      private

      def render_saved(result)
        render json: {
          data: StudioRenderSerializer.new(result.render).serializable_hash[:data],
          meta: { draft_id: result.draft&.id }
        }, status: :created
      end

      def set_template
        @template = current_workspace.studio_templates.find(params[:studio_template_id])
      end

      def values_param
        raw = params[:values]
        raw = JSON.parse(raw) if raw.is_a?(String)
        raw.is_a?(ActionController::Parameters) ? raw.to_unsafe_h : raw.to_h
      rescue JSON::ParserError, TypeError
        {}
      end
    end
  end
end
