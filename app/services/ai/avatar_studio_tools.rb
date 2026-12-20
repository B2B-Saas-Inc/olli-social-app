# frozen_string_literal: true

require "ruby_pi"

module Ai
  # Avatar tools for Studio: list and read templates; make one from a Library
  # image, a description, a blank canvas or a Figma frame; suggest copy to fill
  # one; and make its finished image. StudioTools checks the plan and the
  # module flag. Included through AvatarFeatureTools, with @workspace and @user.
  module AvatarStudioTools
    private

    def studio_tools
      studio = StudioTools.new(workspace: @workspace, user: @user)
      studio_read_tools(studio) + studio_make_tools(studio)
    end

    def studio_size
      ::RubyPi::Schema.string("Shape of the design (default 1:1)", enum: StudioTools::SIZES)
    end

    def studio_make_tools(studio)
      [
        ::RubyPi::Tool.define(
          name: "design_studio_template",
          description: StudioTools::DESIGN_DESCRIPTION,
          category: :studio,
          parameters: ::RubyPi::Schema.object(
            prompt: ::RubyPi::Schema.string("How the design should look and what it is for, in the user's words " \
                                            "(at most 1000 characters)", required: true),
            name: ::RubyPi::Schema.string("Template name"),
            size: studio_size
          )
        ) { |args| studio.design(args) },

        ::RubyPi::Tool.define(
          name: "create_blank_studio_template",
          description: StudioTools::BLANK_DESCRIPTION,
          category: :studio,
          parameters: ::RubyPi::Schema.object(name: ::RubyPi::Schema.string("Template name"), size: studio_size)
        ) { |args| studio.blank(args) },

        ::RubyPi::Tool.define(
          name: "import_figma_studio_template",
          description: StudioTools::FIGMA_DESCRIPTION,
          category: :studio,
          parameters: ::RubyPi::Schema.object(
            url: ::RubyPi::Schema.string("Figma link to one frame, with node-id in it", required: true),
            name: ::RubyPi::Schema.string("Template name (default: the frame's name)")
          )
        ) { |args| studio.import_figma(args) },

        ::RubyPi::Tool.define(
          name: "create_studio_image",
          description: StudioTools::IMAGE_DESCRIPTION,
          category: :studio,
          parameters: ::RubyPi::Schema.object(
            template_id: ::RubyPi::Schema.string("Template UUID", required: true),
            values: ::RubyPi::Schema.object.merge(description: "Field key to its value (see get_studio_template)"),
            feed_item_id: ::RubyPi::Schema.string("RSS item UUID to fill the feed-bound layers from, or \"latest\""),
            feed_id: ::RubyPi::Schema.string("With feed_item_id \"latest\": the RSS feed UUID to take the newest item of"),
            caption: ::RubyPi::Schema.string("Post text for the draft, when compose is true"),
            compose: ::RubyPi::Schema.boolean("true to also save a draft with the image attached")
          )
        ) { |args| studio.make_image(args) }
      ]
    end

    def studio_read_tools(studio)
      [
        ::RubyPi::Tool.define(
          name: "get_studio_templates",
          description: StudioTools::LIST_DESCRIPTION,
          category: :studio,
          parameters: ::RubyPi::Schema.object(limit: ::RubyPi::Schema.integer("Max results (default: 20)"))
        ) { |args| studio.list(args) },

        ::RubyPi::Tool.define(
          name: "get_studio_template",
          description: StudioTools::SHOW_DESCRIPTION,
          category: :studio,
          parameters: ::RubyPi::Schema.object(template_id: ::RubyPi::Schema.string("Template UUID", required: true))
        ) { |args| studio.show(args) },

        ::RubyPi::Tool.define(
          name: "create_studio_template",
          description: StudioTools::CREATE_DESCRIPTION,
          category: :studio,
          parameters: ::RubyPi::Schema.object(
            asset_id: ::RubyPi::Schema.string("UUID of a Library image (see get_assets)", required: true),
            name: ::RubyPi::Schema.string("Template name")
          )
        ) { |args| studio.create(args) },

        ::RubyPi::Tool.define(
          name: "suggest_studio_copy",
          description: StudioTools::SUGGEST_DESCRIPTION,
          category: :studio,
          parameters: ::RubyPi::Schema.object(
            template_id: ::RubyPi::Schema.string("Template UUID", required: true),
            topic: ::RubyPi::Schema.string("What the post is about", required: true)
          )
        ) { |args| studio.suggest_copy(args) }
      ]
    end
  end
end
