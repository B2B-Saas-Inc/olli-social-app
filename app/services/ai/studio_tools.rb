# frozen_string_literal: true

module Ai
  # The avatar's Studio tools. Studio needs the Team plan and the studio module
  # flag, as the Studio endpoints do. Templates start the ways the Studio page
  # starts them (Studio::TemplateStart), and make_image has the server draw
  # and save a finished image (Studio::Draw), so the avatar can go from a
  # request to an image in the Library or on a draft.
  class StudioTools
    SIZES = Studio::TemplateStart::SIZES.keys.freeze
    LIST_DESCRIPTION = "List the workspace's Studio templates: reusable post designs with fields to fill in. " \
                       "Studio needs the Team plan."
    SHOW_DESCRIPTION = "Read one Studio template: its status, caption and the fields to fill in (text fields " \
                       "with their limits, and image fields)."
    CREATE_DESCRIPTION = "Make a Studio template from an image in the Library (a PNG, JPEG or WebP screenshot of a " \
                         "post, up to 10 MB). Olli reads it into a template in the background, which takes about " \
                         "a minute and uses one AI request; check it with get_studio_template."
    DESIGN_DESCRIPTION = "Have Olli design a new Studio template from a description of how it should look and what " \
                         "it is for. Say so in the prompt when it is for posts made from articles or an RSS feed: " \
                         "its layers then come bound to the feed ({{title}}, {{image}} and the rest). Takes about a " \
                         "minute in the background and uses one AI request; check it with get_studio_template, then " \
                         "give the user the editor link to adjust it."
    BLANK_DESCRIPTION = "Start an empty Studio template for the user to build by hand in the layer editor. Uses no " \
                        "AI request. Give the user the editor link."
    FIGMA_DESCRIPTION = "Bring one Figma frame in as a Studio template, from a link to the frame (Copy link to " \
                        "selection in Figma). The user must have connected Figma on the Studio page first. Text, " \
                        "shapes and pictures stay editable, and a feed token written in the frame ({{title}} in a " \
                        "text layer, {{image}} in a picture's layer name) binds that layer to the RSS feed. Uses no " \
                        "AI request; check it with get_studio_template."
    SUGGEST_DESCRIPTION = "Write copy for each text field of a ready Studio template, about a topic. Uses one AI " \
                          "request. Returns the values: pass them to create_studio_image to make the image, or give " \
                          "the user the editor link to adjust them first."
    IMAGE_DESCRIPTION = "Make the finished image from a ready Studio template and save it to the Library, in the " \
                        "template's own size and the other standard post shapes. values fills the fields (text by " \
                        "field key; an image field takes {\"asset_id\": ...}); a field left out keeps the " \
                        "template's sample content. feed_item_id fills the layers bound to the RSS feed " \
                        "({{title}}, {{image}} and the rest) from that RSS item, or from the newest one with " \
                        "\"latest\" (of feed_id when given); values still go on top. With compose true it also " \
                        "saves a draft with the image attached: give a caption, or with a feed item the template's " \
                        "caption for it is used and the draft links to the item. Uses no AI request. Nothing is published."

    def initialize(workspace:, user:)
      @workspace = workspace
      @user = user
    end

    def list(input)
      gated do
        templates = @workspace.studio_templates.listed.includes(:created_by).recent.limit((input[:limit] || 20).to_i.clamp(1, 100))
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

    def design(input)
      start { |starter| starter.from_prompt(prompt: input[:prompt], name: input[:name], size: input[:size]) }
    end

    def blank(input)
      start("It is ready to build in the editor.") { |starter| starter.blank(name: input[:name], size: input[:size]) }
    end

    def import_figma(input)
      start { |starter| starter.from_figma(url: input[:url], name: input[:name]) }
    end

    def make_image(input)
      gated do
        template = @workspace.studio_templates.find_by(id: input[:template_id])
        next not_found unless template
        next refusal("You can't make images from this template.") unless policy(template).render?

        feed_item = Studio::Draw.feed_item(@workspace, input[:feed_item_id], feed_id: input[:feed_id])
        next refusal("You can't read that feed item.") if feed_item && !policy(feed_item).show?

        compose = input[:compose] == true
        next refusal("Write the post text to save a draft.") if compose && input[:caption].to_s.strip.blank? && feed_item.nil?

        result = Studio::Draw.new(template: template, user: @user)
                             .call(values: input[:values].to_h, caption: input[:caption], compose: compose, feed_item: feed_item)
        { success: true, template_id: template.id, asset_id: result.asset.id, image_url: PublicBlobUrl.for(result.asset.file),
          draft_id: result.draft&.id, editor_path: editor_path(template),
          message: result.draft ? "Saved to the Library and to a draft. Nothing is published." : "Saved to the Library." }.compact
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
          message: "Pass these values to create_studio_image, or give the user the editor link to adjust them." }
      end
    end

    private

    def gated
      refusal = FeatureGate.new(workspace: @workspace, user: @user).refusal(module_flag: :studio, plan_feature: :studio)
      return refusal if refusal

      yield
    rescue BaseService::QuotaExceededError => e
      { success: false, code: "AI_QUOTA_EXCEEDED", error: e.message, upgrade_url: FeatureGate::UPGRADE_URL }
    rescue Studio::TemplateStart::Refused => e
      { success: false, code: e.code, error: e.message }
    rescue Studio::TemplateSchema::Invalid, Studio::RenderSaver::Refused, ActiveRecord::RecordNotFound => e
      refusal(e.message)
    end

    # Starts a template with Studio::TemplateStart, for a person who may.
    def start(message = "Olli is working on it. Check it with get_studio_template in a minute.")
      gated do
        next refusal("You can't make Studio templates in this workspace.") unless
          policy(StudioTemplate.new(workspace: @workspace, created_by: @user)).create?

        template = yield Studio::TemplateStart.new(workspace: @workspace, user: @user)
        { success: true, template: summary(template), message: message }
      end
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
      { id: template.id, name: template.name, status: template.status, origin: template.origin,
        failure_reason: template.failure_reason, renders_count: template.renders_count, updated_at: template.updated_at,
        editor_path: editor_path(template) }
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
