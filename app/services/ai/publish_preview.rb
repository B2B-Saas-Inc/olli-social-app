# frozen_string_literal: true

module Ai
  # What SocialPublishing shows under the assistant's reply for anything waiting
  # on the user's confirmation. Written by the server, so the person sees exactly
  # what would be sent, whatever the model wrote about it.
  module PublishPreview
    # What can be turned on in chat, by the kind it is held as. Each class has
    # .preview and #carry_out_enable.
    TURN_ON = { AutomationTools::KIND => AutomationTools, CommentCampaignTools::KIND => CommentCampaignTools }.freeze

    # The markdown for what was prepared in this turn, or nil.
    def preview_notice
      posts = @pending&.posts_prepared_now
      return if posts.blank?

      heading, ask = preview_wording(posts)
      ["---", heading, *posts.map { |post| preview_block(post) }, "#{ask}, or tell me what to change."].join("\n\n")
    end

    # A prepared post's files. Posts prepared before lists were kept name one file.
    def self.media_items(post)
      post["media_items"] || (post["media_asset_id"] ? [{ "asset_id" => post["media_asset_id"] }] : [])
    end

    private

    def preview_wording(posts)
      them = posts.many? ? "them all" : "it"
      case posts.pluck("kind").uniq
      when [nil]
        if posts.all? { |post| post["scheduled_for"] }
          ["**Not scheduled yet.** This is exactly what will be posted:", "Reply **confirm** to schedule #{them}"]
        else
          ["**Not published yet.** This is exactly what will be posted:", "Reply **publish** to send #{them}"]
        end
      when ["rewrite"]
        ["**Not saved yet.** This is exactly what will be posted:", "Reply **confirm** to save #{them}"]
      when [LinkedinReplies::KIND]
        ["**Not sent yet.** This is exactly what will be sent:", "Reply **confirm** to send #{them}"]
      when *TURN_ON.keys.map { |kind| [kind] }
        ["**Not turned on yet.** This is what it will do:", "Reply **confirm** to turn #{them} on"]
      else
        mixed_wording(posts)
      end
    end

    def mixed_wording(posts)
      verb = posts.any? { |post| post["kind"] == LinkedinReplies::KIND } ? "posted or sent" : "posted"
      ["**Nothing has happened yet.** This is exactly what will be #{verb}:",
       "Reply **confirm** to go ahead with all of it"]
    end

    def preview_block(post)
      return reply_preview(post) if post["kind"] == LinkedinReplies::KIND
      return TURN_ON[post["kind"]].preview(@workspace, post) if TURN_ON.key?(post["kind"])

      account = SocialAccount.find_by(id: post["account_id"], workspace_id: @workspace.id)
      name = account ? describe(account) : "Unknown account"
      post["kind"] == "rewrite" ? rewrite_preview(post, name) : post_preview(post, name, account&.platform)
    end

    def reply_preview(post)
      ["**LinkedIn message from your account, in conversation `#{post["thread_id"]}`**",
       literal(post["content"])].join("\n\n")
    end

    # Tags are shown as the network will show them, not as the stored tokens.
    def post_preview(post, name, platform)
      files = Social::MediaList.assets(@workspace.id, PublishPreview.media_items(post))
      replies = Array(post["replies"]).map.with_index(1) do |reply, number|
        "Reply #{number}:\n\n#{literal(as_sent(reply, platform))}"
      end
      heading = "**#{name}**"
      heading += ", scheduled for #{local_time(post["scheduled_for"])}" if post["scheduled_for"]
      warning = "**Outside your posting windows.** #{post["window_warning"]}" if post["window_warning"]
      [heading, warning, literal(as_sent(post["content"], platform)), *replies, files_line(files)].compact.join("\n\n")
    end

    def files_line(files)
      return if files.empty?
      return "#{Social::MediaRules.video?(files.first.file.blob) ? "Video" : "Image"}: #{files.first.name}" if files.one?

      "#{files.size} images, in this order: #{files.map(&:name).join(", ")}"
    end

    def as_sent(text, platform)
      return text if platform.blank? || Mentions::Renderer.ids(text).empty?

      Mentions::Renderer.text(@workspace, text, platform)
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
