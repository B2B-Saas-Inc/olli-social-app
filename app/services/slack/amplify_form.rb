# frozen_string_literal: true

module Slack
  # The modal a member opens from an amplification message in Slack: the same
  # one-click actions the Amplification page offers, sent through the member's
  # own accounts only when they submit it.
  module AmplifyForm
    CALLBACK_ID = "amplify_actions"
    COMMENT_BLOCK = "amplify_comment"
    LABELS = { "repost" => "Reshare as me", "like" => "Like", "comment" => "Comment",
               "self_report" => "I shared it myself (self-reported)" }.freeze

    def self.view(post, options)
      blocks = [{ type: "section", text: { type: "mrkdwn", text: escape(post.content_preview.to_s.truncate(500).presence || "Amplify this post") } }]
      commentable = false

      options.each do |option|
        network = Amplification::Options::NETWORK_NAMES.fetch(option[:platform], option[:platform])
        available = option[:actions].select { |a| a[:available] }
        commentable ||= available.any? { |a| a[:kind] == "comment" }
        choices = available.map { |a| a[:kind] } + (option[:self_report] ? ["self_report"] : [])
        heading = option[:account] ? "*#{network}* as #{escape(option[:account][:name])}" : "*#{network}*"
        heading += " · <#{option[:url]}|Open post>" if option[:url].to_s.match?(%r{\Ahttps://[^\s<>|]+\z})
        blocks << { type: "section", text: { type: "mrkdwn", text: heading } }
        blocks << {
          type: "input", block_id: "net_#{option[:platform]}", optional: true,
          label: { type: "plain_text", text: "On #{network}" },
          element: { type: "checkboxes", action_id: "kinds",
                     options: choices.map { |kind| { text: { type: "plain_text", text: LABELS.fetch(kind) }, value: kind } } }
        }
        notes = option[:actions].reject { |a| a[:available] }.map { |a| "#{LABELS.fetch(a[:kind])}: #{a[:reason]}" }
        blocks << { type: "context", elements: [{ type: "mrkdwn", text: escape(notes.uniq.join("\n")) }] } if notes.any?
      end

      if commentable
        blocks << { type: "input", block_id: COMMENT_BLOCK, optional: true, label: { type: "plain_text", text: "Your comment" },
                    hint: { type: "plain_text", text: "Sent only where you tick Comment. Edit it to sound like you." },
                    element: { type: "plain_text_input", action_id: "text", multiline: true, max_length: AmplificationAction::COMMENT_MAX,
                               initial_value: post.suggested_comment.to_s.truncate(AmplificationAction::COMMENT_MAX) }.compact_blank }
      end

      { type: "modal", callback_id: CALLBACK_ID, private_metadata: { post_id: post.id }.to_json,
        title: { type: "plain_text", text: "Amplify" }, submit: { type: "plain_text", text: "Send" },
        close: { type: "plain_text", text: "Cancel" }, blocks: blocks }
    end

    # [[platform, kind], ...] the member ticked, and their comment.
    def self.choices(values)
      picked = values.filter_map do |block_id, fields|
        platform = block_id.to_s.delete_prefix("net_")
        next if platform == block_id.to_s

        Array(fields.dig("kinds", "selected_options")).map { |o| [platform, o["value"]] }
      end
      [picked.flatten(1), values.dig(COMMENT_BLOCK, "text", "value").to_s.strip.presence]
    end

    def self.result(lines)
      { type: "modal", title: { type: "plain_text", text: "Amplify" }, close: { type: "plain_text", text: "Done" },
        blocks: [{ type: "section", text: { type: "mrkdwn", text: escape(lines.join("\n")) } },
                 { type: "context", elements: [{ type: "mrkdwn", text: "Olli marks each one verified once the network confirms it." }] }] }
    end

    def self.notice(text)
      { type: "modal", title: { type: "plain_text", text: "Amplify" }, close: { type: "plain_text", text: "Close" },
        blocks: [{ type: "section", text: { type: "mrkdwn", text: escape(text) } }] }
    end

    def self.escape(text)
      text.to_s.gsub("&", "&amp;").gsub("<", "&lt;").gsub(">", "&gt;")
    end
  end
end
