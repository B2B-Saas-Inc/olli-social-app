# frozen_string_literal: true

module Ai
  # What SocialPublishing shows under the assistant's reply for anything waiting
  # on the user's confirmation. Written by the server, so the person sees exactly
  # what would be sent, whatever the model wrote about it.
  module PublishPreview
    # The markdown for what was prepared in this turn, or nil.
    def preview_notice
      posts = @pending&.posts_prepared_now
      return if posts.blank?

      heading, ask = preview_wording(posts)
      ["---", heading, *posts.map { |post| preview_block(post) }, "#{ask}, or tell me what to change."].join("\n\n")
    end

    private

    def preview_wording(posts)
      rewrites = posts.count { |post| post["kind"] == "rewrite" }
      several = posts.many?
      if rewrites.zero?
        ["**Not published yet.** This is exactly what will be posted:",
         "Reply **publish** to send #{several ? "them all" : "it"}"]
      elsif rewrites == posts.size
        ["**Not saved yet.** This is exactly what will be posted:",
         "Reply **confirm** to save #{several ? "them all" : "it"}"]
      else
        ["**Nothing has happened yet.** This is exactly what will be posted:",
         "Reply **confirm** to go ahead with all of it"]
      end
    end

    def preview_block(post)
      account = SocialAccount.find_by(id: post["account_id"], workspace_id: @workspace.id)
      name = account ? describe(account) : "Unknown account"
      post["kind"] == "rewrite" ? rewrite_preview(post, name) : post_preview(post, name)
    end

    def post_preview(post, name)
      image = post["media_asset_id"] && @workspace.assets.find_by(id: post["media_asset_id"])
      ["**#{name}**", literal(post["content"]), ("Image: #{image.name}" if image)].compact.join("\n\n")
    end

    def rewrite_preview(post, name)
      event = @workspace.calendar_events.find_by(id: post["event_id"])
      heading = "**New text for the scheduled post to #{name}**"
      heading += ", going out #{time_of(event)}" if event&.status_scheduled?
      title = post["changes"]["title"]
      [heading, literal(post["content"]), ("New calendar title: #{title}" if title)].compact.join("\n\n")
    end

    # A fence longer than any run of backticks in the text keeps it literal.
    def literal(content)
      return "(no text)" if content.blank?

      fence = "`" * [content.scan(/`+/).map(&:length).max.to_i + 1, 3].max
      "#{fence}text\n#{content}\n#{fence}"
    end

    def time_of(event)
      "on #{event.scheduled_for.utc.strftime("%-d %b %Y at %H:%M UTC")}"
    end
  end
end
