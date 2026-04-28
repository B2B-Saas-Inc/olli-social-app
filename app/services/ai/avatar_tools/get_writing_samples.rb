# frozen_string_literal: true

module Ai
  module AvatarTools
    # Lists writing samples defining the workspace brand voice.
    class GetWritingSamples < BaseTool
      def self.definition
        {
          name: "get_writing_samples",
          description: "List writing samples that define the workspace's brand voice and writing style. " \
                       "Use these samples to understand the desired tone before generating content.",
          parameters: { type: "object", properties: {
            limit: { type: "integer", description: "Max results (default: 20)" }
          } }
        }
      end

      def call(input)
        samples = workspace.writing_samples.limit(input["limit"] || 20).order(created_at: :desc)
        {
          writing_samples: samples.map { |s|
            { id: s.id, title: s.title, content: s.content, platform: s.platform, created_at: s.created_at }
          },
          total: samples.count
        }
      end
    end
  end
end
