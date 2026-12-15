# frozen_string_literal: true

require "ruby_pi"

module Ai
  # Avatar tools for Studio: list and read templates, make one from a Library
  # image, and suggest copy to fill one. StudioTools checks the plan and the
  # module flag. Included through AvatarFeatureTools, with @workspace and @user.
  module AvatarStudioTools
    private

    def studio_tools
      studio = StudioTools.new(workspace: @workspace, user: @user)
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
