# frozen_string_literal: true

module Ai
  module AvatarTools
    # Lists posts in the amplification queue.
    class GetAmplificationPosts < BaseTool
      def self.definition
        {
          name: "get_amplification_posts",
          description: "List posts in the amplification queue. Amplification posts are content shared " \
                       "with team members for coordinated engagement (likes, comments, reshares).",
          parameters: { type: "object", properties: {
            status: { type: "string", enum: %w[active completed expired], description: "Filter by amplification status" },
            limit: { type: "integer", description: "Max results (default: 20)" }
          } }
        }
      end

      def call(input)
        posts = workspace.amplification_posts
        posts = posts.where(status: input["status"]) if input["status"].present?
        posts = posts.limit(input["limit"] || 20).order(created_at: :desc)
        {
          amplification_posts: posts.map { |p|
            { id: p.id, content_preview: p.content_preview&.truncate(200), platform: p.platform,
              status: p.status, participants_count: p.participants.count,
              post_url: p.post_url, created_at: p.created_at }
          },
          total: posts.count
        }
      end
    end
  end
end
