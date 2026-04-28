# frozen_string_literal: true

module Ai
  module AvatarTools
    # Joins an amplification post as a participant.
    class JoinAmplificationPost < BaseTool
      def self.definition
        {
          name: "join_amplification_post",
          description: "Join an amplification post as a participant, signaling that you will engage " \
                       "with the post (like, comment, or reshare it).",
          parameters: { type: "object", properties: {
            amplification_post_id: { type: "string", description: "UUID of the amplification post to join" }
          }, required: ["amplification_post_id"] }
        }
      end

      def call(input)
        amp_post = workspace.amplification_posts.find(input["amplification_post_id"])
        amp_post.participants.find_or_create_by(user: user)
        {
          success: true,
          message: "Joined amplification for '#{amp_post.content_preview&.truncate(50)}'",
          participants_count: amp_post.participants.count
        }
      rescue ActiveRecord::RecordNotFound
        { error: "Amplification post not found" }
      end
    end
  end
end
