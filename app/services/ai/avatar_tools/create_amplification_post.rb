# frozen_string_literal: true

module Ai
  module AvatarTools
    # Adds a post to the amplification queue for team engagement.
    class CreateAmplificationPost < BaseTool
      def self.definition
        {
          name: "create_amplification_post",
          description: "Add a post to the amplification queue for team members to engage with " \
                       "(like, comment, reshare). Requires the original post/calendar event ID.",
          parameters: { type: "object", properties: {
            calendar_event_id: { type: "string", description: "UUID of the published post/calendar event to amplify" },
            platform: { type: "string", enum: %w[linkedin twitter], description: "Platform the post is on (default: linkedin)" },
            content_preview: { type: "string", description: "Preview text for team members" },
            message: { type: "string", description: "Optional message to team about how to engage" },
            post_url: { type: "string", description: "Public URL of the live post" }
          }, required: ["calendar_event_id"] }
        }
      end

      def call(input)
        event = workspace.calendar_events.find(input["calendar_event_id"])
        amp_post = workspace.amplification_posts.new(
          calendar_event: event,
          platform: input["platform"] || event.platform || "linkedin",
          content_preview: input["content_preview"] || event.body&.truncate(200),
          message: input["message"], post_url: input["post_url"],
          status: "active", created_by: user
        )
        if amp_post.save
          { success: true, amplification_post: { id: amp_post.id, status: amp_post.status, platform: amp_post.platform } }
        else
          { success: false, errors: amp_post.errors.full_messages }
        end
      end
    end
  end
end
