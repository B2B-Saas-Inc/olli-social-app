# frozen_string_literal: true

module Ai
  # The avatar's Studio tools. Studio needs the Team plan and the studio module
  # flag, as the Studio endpoints do. The finished image is drawn in the browser,
  # so the avatar fills a template and hands over the editor; it cannot export.
  class StudioTools
    LIST_DESCRIPTION = "List the workspace's Studio templates: reusable post graphics read from screenshots. " \
                       "Studio needs the Team plan."
    SHOW_DESCRIPTION = "Read one Studio template: its status, caption and the fields to fill in (text fields " \
                       "with their limits, and image fields)."
    CREATE_DESCRIPTION = "Make a Studio template from an image in the Library (a PNG, JPEG or WebP screenshot of a " \
                         "post, up to 10 MB). Olli reads it into a template in the background, which takes about " \
                         "a minute and uses one AI request; check it with get_studio_template."
    SUGGEST_DESCRIPTION = "Write copy for each text field of a ready Studio template, about a topic. Uses one AI " \
                          "request. Returns the values and the editor link: the image itself is drawn and saved " \
                          "in the Studio editor, so give the user the link to finish and export it."

    def initialize(workspace:, user:)
      @workspace = workspace
      @user = user
    end

    def list(input)
      gated do
        templates = @workspace.studio_templates.includes(:created_by).recent.limit((input[:limit] || 20).to_i.clamp(1, 100))
        { templates: templates.map { |template| summary(template) } }
      end
    end

    def show(input)
      gated do
        template = @workspace.studio_templates.find_by(id: input[:template_id])
        next not_found unless template

        summary(template).merge(caption: template.definition.dig("caption", "text"), fields: fields(template))
      end
    end

    def create(input)
      gated do
        template = @workspace.studio_templates.build(created_by: @user)
        next refusal("You can't make Studio templates in this workspace.") unless policy(template).create?

        asset = @workspace.assets.find_by(id: input[:asset_id])
        problem = source_problem(asset)
        next refusal(problem) if problem

        BaseService.new.check_quota!(workspace: @workspace)
        template.name = input[:name].presence&.slice(0, 120) || asset.name.to_s.slice(0, 80).presence || "Template"
        template.source_image.attach(asset.file.blob)
        template.save!
        StudioExtractTemplateJob.perform_later(template.id, @user.id)
        { success: true, template: summary(template),
          message: "Olli is reading the image. Check it with get_studio_template in a minute." }
      end
    end

    def suggest_copy(input)
      gated do
        template = @workspace.studio_templates.find_by(id: input[:template_id])
        next not_found unless template
        next refusal("This template is not ready yet.") unless template.ready?
        next refusal("Say what the post is about.") if input[:topic].to_s.strip.blank?

        values = StudioTemplateService.new.suggest_copy(template: template, topic: input[:topic].to_s.strip.slice(0, 500),
                                                        user: @user)
        { success: true, template_id: template.id, values: values, editor_path: editor_path(template),
          message: "Give the user the editor link to place these values, add images and export the graphic." }
      end
    end

    private

    def gated
      refusal = FeatureGate.new(workspace: @workspace, user: @user).refusal(module_flag: :studio, plan_feature: :studio)
      return refusal if refusal

      yield
    rescue BaseService::QuotaExceededError => e
      { success: false, code: "AI_QUOTA_EXCEEDED", error: e.message, upgrade_url: FeatureGate::UPGRADE_URL }
    rescue Studio::TemplateSchema::Invalid => e
      refusal(e.message)
    end

    def policy(template)
      StudioTemplatePolicy.new(@user, template)
    end

    def source_problem(asset)
      return "Image not found with ID given. Use get_assets to find one." unless asset&.file&.attached?

      blob = asset.file.blob
      return "The image must be a PNG, JPEG or WebP." unless StudioTemplate::SOURCE_TYPES.include?(blob.content_type)

      "The image must be at most 10 MB." if blob.byte_size > StudioTemplate::MAX_SOURCE_BYTES
    end

    def summary(template)
      { id: template.id, name: template.name, status: template.status, failure_reason: template.failure_reason,
        renders_count: template.renders_count, updated_at: template.updated_at, editor_path: editor_path(template) }
    end

    def fields(template)
      template.fields.map { |field| field.slice("key", "label", "kind", "max_chars") }
    end

    def editor_path(template)
      "/studio/#{template.id}"
    end

    def not_found
      refusal("Studio template not found. Use get_studio_templates to find one.")
    end

    def refusal(message)
      { success: false, error: message }
    end
  end
end
