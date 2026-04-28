# frozen_string_literal: true

module Ai
  module AvatarTools
    # Lists saved compose prompt templates.
    class GetComposePrompts < BaseTool
      def self.definition
        {
          name: "get_compose_prompts",
          description: "List saved compose prompt templates for content generation. These are reusable " \
                       "prompts with pre-configured tone, structure, and platform settings.",
          parameters: { type: "object", properties: {
            limit: { type: "integer", description: "Max results (default: 20)" }
          } }
        }
      end

      def call(input)
        prompts = workspace.compose_prompts.limit(input["limit"] || 20).order(created_at: :desc)
        {
          compose_prompts: prompts.map { |p|
            { id: p.id, title: p.title, prompt_text: p.prompt_text, platform: p.platform,
              tone: p.tone, length: p.length, created_at: p.created_at }
          },
          total: prompts.count
        }
      end
    end
  end
end
