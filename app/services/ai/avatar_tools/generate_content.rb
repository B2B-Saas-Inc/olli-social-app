# frozen_string_literal: true

module Ai
  module AvatarTools
    # Generates AI-powered social media content.
    class GenerateContent < BaseTool
      def self.definition
        {
          name: "generate_content",
          description: "Generate AI-powered social media content for a given topic and platform.",
          parameters: { type: "object", properties: {
            topic: { type: "string", description: "Topic or subject for the post (required)" },
            platform: { type: "string", enum: %w[linkedin twitter facebook instagram], description: "Target platform (default: linkedin)" },
            tone: { type: "string", enum: %w[professional casual friendly authoritative humorous], description: "Writing tone (default: professional)" },
            length: { type: "string", enum: %w[short medium long], description: "Post length (default: medium)" }
          }, required: ["topic"] }
        }
      end

      # Delegate to the content generation service.
      #
      # @param input [Hash] required: "topic"
      # @return [Hash] :content and :tokens_used, or :error
      def call(input)
        service = Ai::ContentGenerationService.new
        result = service.generate_post(
          platform: input["platform"] || "linkedin", topic: input["topic"],
          tone: input["tone"] || "professional", length: input["length"] || "medium",
          workspace: workspace, user: user
        )
        { content: result[:content], tokens_used: result[:tokens_used] }
      rescue StandardError => e
        { error: "Content generation failed: #{e.message}" }
      end
    end
  end
end
