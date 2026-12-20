# frozen_string_literal: true

module Api
  module V1
    # Studio: post designs kept as templates, filled in and exported. This
    # controller reads a screenshot into one; StudioTemplateStartsController
    # starts one the other ways. Team plan and up, behind the studio module flag.
    class StudioTemplatesController < BaseController
      include StudioUploads
      include StudioRefusals

      require_module :studio
      require_feature :studio

      before_action :set_template, except: %i[index create]

      PNG = "image/png"
      MAX_RENDER_BYTES = 20.megabytes
      MAX_THUMBNAIL_BYTES = 2.megabytes

      # GET /v1/workspaces/:workspace_id/studio/templates
      def index
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        templates = policy_scope(current_workspace.studio_templates)
                    .with_attached_thumbnail.includes(:created_by).recent
        # One-off designs the agents made for a post are listed only when asked for.
        templates = StudioTemplate::ORIGINS.include?(params[:origin]) ? templates.where(origin: params[:origin]) : templates.listed
        render_paginated(templates, StudioTemplateSerializer)
      end

      # GET /v1/workspaces/:workspace_id/studio/templates/:id
      def show
        authorize @template
        render_template(@template)
      end

      # POST /v1/workspaces/:workspace_id/studio/templates
      # Multipart: source_image (PNG, JPEG or WebP), name (optional).
      def create
        template = current_workspace.studio_templates.build(created_by: current_user)
        authorize template

        file = params[:source_image]
        if (refusal = image_refusal(file, StudioTemplate::SOURCE_TYPES, StudioTemplate::MAX_SOURCE_BYTES))
          return render_error(refusal, code: "INVALID_IMAGE")
        end

        ::Ai::BaseService.new.check_quota!(workspace: current_workspace)
        template.name = params[:name].presence || default_name(file)
        template.source_image.attach(file)
        template.save!
        StudioExtractTemplateJob.perform_later(template.id, current_user.id)
        render_template(template, status: :created)
      end

      # PATCH /v1/workspaces/:workspace_id/studio/templates/:id
      # definition may be an object or a JSON string (multipart sends a string).
      def update
        authorize @template
        return render_error("This template is still being read.", code: "NOT_READY") if @template.extracting?

        thumbnail = params[:thumbnail]
        if thumbnail.present? && (refusal = image_refusal(thumbnail, [PNG], MAX_THUMBNAIL_BYTES))
          return render_error(refusal, code: "INVALID_IMAGE")
        end

        @template.name = params[:name] if params.key?(:name)
        @template.use_brand_kit = ActiveModel::Type::Boolean.new.cast(params[:use_brand_kit]) if params.key?(:use_brand_kit)
        if params.key?(:definition)
          @template.definition = ::Studio::TemplateSchema.normalize(definition_param)
          @template.status = "ready"
          @template.failure_reason = nil
        end
        @template.thumbnail.attach(thumbnail) if thumbnail.present?
        @template.save!
        render_template(@template)
      end

      # DELETE /v1/workspaces/:workspace_id/studio/templates/:id
      # Images already made stay in the Library.
      def destroy
        authorize @template
        @template.destroy!
        head :no_content
      end

      # POST /v1/workspaces/:workspace_id/studio/templates/:id/duplicate
      def duplicate
        authorize @template, :show?
        authorize current_workspace.studio_templates.build(created_by: current_user), :create?
        return render_error("Only a finished template can be copied.", code: "NOT_READY") unless @template.ready?

        copy = current_workspace.studio_templates.create!(
          created_by: current_user, name: "#{@template.name} copy".slice(0, 120), status: "ready",
          definition: @template.definition, source_box: @template.source_box, use_brand_kit: @template.use_brand_kit,
          ai_model: @template.ai_model, origin: copy_origin(@template), prompt: @template.prompt
        )
        copy.source_image.attach(@template.source_image.blob) if @template.source_image.attached?
        copy.thumbnail.attach(@template.thumbnail.blob) if @template.thumbnail.attached?
        render_template(copy, status: :created)
      end

      # POST /v1/workspaces/:workspace_id/studio/templates/:id/retry
      # Builds a failed template again: the screenshot is read or the design
      # made once more (one more AI request each), or the Figma frame imported.
      def retry
        authorize @template
        unless @template.failed? && ::Studio::TemplateBuild.buildable?(@template)
          return render_error("Only a template that failed can be tried again.", code: "NOT_FAILED")
        end

        ::Ai::BaseService.new.check_quota!(workspace: current_workspace) if @template.ai_built?
        @template.update!(status: "extracting", failure_reason: nil)
        ::Studio::TemplateBuild.start(@template, current_user)
        render_template(@template)
      end

      # GET /v1/workspaces/:workspace_id/studio/templates/:id/source
      # The screenshot's bytes, served from here so the editor's canvas can
      # read them without a cross-origin taint.
      def source
        authorize @template, :show?
        return head :not_found unless @template.source_image.attached?

        send_blob(@template.source_image.blob)
      end

      # POST /v1/workspaces/:workspace_id/studio/templates/:id/suggest_copy
      # { topic } -> { data: { values: { field_key => text } } }. One AI request.
      def suggest_copy
        authorize @template
        return render_error("This template is not ready yet.", code: "NOT_READY") unless @template.ready?

        topic = params[:topic].to_s.strip
        return render_error("Say what the post is about.", code: "TOPIC_REQUIRED") if topic.blank?

        values = ::Ai::StudioTemplateService.new.suggest_copy(template: @template, topic: topic.slice(0, 500),
                                                              user: current_user)
        render json: { data: { values: values } }
      end

      private

      def set_template
        @template = current_workspace.studio_templates.find(params[:id])
      end

      def render_template(template, status: :ok)
        render_resource(template, StudioTemplateSerializer, status: status, params: { detail: true })
      end

      def definition_param
        raw = params[:definition]
        raw = JSON.parse(raw) if raw.is_a?(String)
        raw.is_a?(ActionController::Parameters) ? raw.to_unsafe_h : raw
      rescue JSON::ParserError
        raise ::Studio::TemplateSchema::Invalid, "The template is not valid JSON."
      end

      # A copy of an agent's one-off design is a template of the person's own.
      def copy_origin(template)
        template.origin == "agent" ? "prompt" : template.origin
      end

      def default_name(file)
        base = File.basename(file.original_filename.to_s, ".*").tr("_-", "  ").squish
        base.presence&.slice(0, 80) || "Template #{Time.current.strftime("%b %-d")}"
      end

      def send_blob(blob)
        send_data blob.download, type: blob.content_type, disposition: "inline"
      end
    end
  end
end
