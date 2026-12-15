# frozen_string_literal: true

class SlackAmplification < ApplicationRecord
  DEFAULT_MESSAGE = "{User} just posted:\n- [links]\nPlease like, comment, and or share/repost to amplify."

  belongs_to :workspace
  belongs_to :user
  has_many :calendar_events, dependent: :nullify

  scope :ready, lambda {
    waiting = CalendarEvent.where.not(slack_amplification_id: nil).where(status: %i[scheduled publishing processing])
    where(status: "pending").where.not(id: waiting.select(:slack_amplification_id))
  }

  def self.permitted?(workspace, user)
    !workspace.suspended? && !user.disabled_at? &&
      AmplificationPostPolicy.new(user, AmplificationPost.new(workspace: workspace)).create? &&
      FeatureFlagService.flags_for(workspace: workspace, user: user)["amplify"] == true
  end

  # Whether a member may act on an amplification from Slack or a queued job:
  # the same checks as the Amplification page (Billable's subscription gate, an
  # active member, the module on).
  def self.amplify_allowed?(workspace, user)
    subscription = workspace.workspace_subscription
    !workspace.suspended? && !user.disabled_at? && (subscription.nil? || subscription.permits_use?) &&
      AmplificationPostPolicy.new(user, AmplificationPost.new(workspace: workspace)).show? &&
      FeatureFlagService.flags_for(workspace: workspace, user: user)["amplify"] == true
  end

  # Resolve again at delivery: never follow a reconnect to a different team or a
  # shared channel's reassignment to another olli workspace.
  def channel_service
    raise Social::Composer::Invalid, ["Choose a public Slack channel for this workspace"] unless channel_id.to_s.match?(/\AC[A-Z0-9]+\z/)

    connection = Slack::Team.find(team_id)&.destination(channel_id)
    unless connection && connection.integration.workspace_id == workspace_id && !connection.refusal
      raise Social::Composer::Invalid, ["This Slack channel is not connected to this workspace"]
    end

    service = Slack::ChannelService.new(connection.integration)
    channel = service.channel_info(channel_id)
    unless channel[:id] == channel_id && channel[:is_channel] && channel[:is_private] == false && !channel[:is_archived]
      raise Social::Composer::Invalid, ["Choose an active public Slack channel"]
    end

    service
  rescue Slack::ApiClient::SlackApiError, Faraday::Error, JSON::ParserError
    raise Social::Composer::Invalid, ["Could not verify this Slack channel. Check the connection and try again."]
  end

  # The message as Slack blocks, with buttons that open the one-click actions
  # (Slack::AmplifyForm) for whoever clicks, and a link to the post in Olli.
  def blocks(text, post)
    [
      { type: "section", text: { type: "mrkdwn", text: text } },
      { type: "actions", block_id: "amplify_#{post.id}", elements: [
        { type: "button", action_id: Slack::InteractiveService::AMPLIFY_OPEN, style: "primary", value: post.id,
          text: { type: "plain_text", text: "Amplify from Slack" } },
        { type: "button", action_id: Slack::InteractiveService::AMPLIFY_LINK,
          url: Slack::WebAppLink.to("/amplification/#{post.id}", workspace_id: workspace_id),
          text: { type: "plain_text", text: "Open in Olli" } }
      ] }
    ]
  end

  def rendered_message(links)
    bullets = links.map { |link| "- #{link.fetch(:url)}" }.join("\n")
    template = message.include?("[links]") ? message : "#{message}\n[links]"
    template.gsub(/\{User\}|(?:^-[ \t]*)?\[links\]/) { |token| token == "{User}" ? user.full_name : bullets }
            .gsub("&", "&amp;").gsub("<", "&lt;").gsub(">", "&gt;")
  end
end
