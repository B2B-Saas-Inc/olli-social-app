# frozen_string_literal: true

module Slack
  class CommandService
    def handle(command:, text:, team_id:, user_id:, channel_id:, response_url:, trigger_id:)
      subcommand, *args = text.to_s.strip.split(/\s+/)

      case subcommand&.downcase
      when "help", nil, ""
        help_response
      when "schedule"
        schedule_response(args.join(" "), team_id, channel_id)
      when "drafts"
        drafts_response(team_id, channel_id)
      when "campaigns"
        campaigns_response(team_id, channel_id)
      when "status"
        status_response(team_id, channel_id)
      when "workspace"
        workspace_response(args.join(" "), team_id, channel_id, user_id)
      else
        unknown_command_response(subcommand)
      end
    end

    private

    def help_response
      {
        response_type: "ephemeral",
        blocks: [
          {
            type: "section",
            text: {
              type: "mrkdwn",
              text: "*olli Commands*"
            }
          },
          { type: "divider" },
          {
            type: "section",
            text: {
              type: "mrkdwn",
              text: [
                "`/olli help` - Show this help message",
                "`/olli schedule <text>` - Schedule a social media post",
                "`/olli drafts` - View your recent drafts",
                "`/olli campaigns` - View active campaigns",
                "`/olli status` - Check integration status",
                "`/olli workspace [name]` - Show or set the olli workspace this channel acts in"
              ].join("\n")
            }
          }
        ]
      }
    end

    def schedule_response(text, team_id, channel_id)
      if text.blank?
        return {
          response_type: "ephemeral",
          text: "Please provide the post content. Usage: `/olli schedule Your post text here`"
        }
      end

      integration, refused = acting_integration(team_id, channel_id)
      return refused if refused

      workspace = integration.workspace

      draft = workspace.drafts.create!(
        user: integration.user,
        content: text,
        platform: "linkedin"
      )

      {
        response_type: "ephemeral",
        blocks: [
          {
            type: "section",
            text: {
              type: "mrkdwn",
              text: "Draft created! You can review and schedule it in the olli dashboard."
            }
          },
          {
            type: "section",
            fields: [
              { type: "mrkdwn", text: "*Content:*\n#{text.truncate(200)}" },
              { type: "mrkdwn", text: "*Draft ID:*\n#{draft.id}" }
            ]
          },
          {
            type: "actions",
            elements: [
              {
                type: "button",
                text: { type: "plain_text", text: "Open in olli" },
                url: draft_url(draft),
                action_id: "open_draft"
              }
            ]
          }
        ]
      }
    rescue StandardError => e
      Rails.logger.error("[SlackCommand] Error creating draft: #{e.message}")
      { response_type: "ephemeral", text: "Something went wrong creating your draft. Please try again." }
    end

    def drafts_response(team_id, channel_id)
      integration, refused = acting_integration(team_id, channel_id)
      return refused if refused

      workspace = integration.workspace
      drafts = workspace.drafts.where(user: integration.user).order(created_at: :desc).limit(5)

      return { response_type: "ephemeral", text: "You don't have any drafts yet. Create one with `/olli schedule <text>`" } if drafts.empty?

      blocks = [
        { type: "section", text: { type: "mrkdwn", text: "*Your Recent Drafts*" } },
        { type: "divider" }
      ]

      drafts.each do |draft|
        blocks << {
          type: "section",
          text: {
            type: "mrkdwn",
            text: "#{draft.content&.truncate(150)}\n_#{draft.platform} - #{draft.created_at.strftime("%b %d, %Y")}_"
          },
          accessory: {
            type: "button",
            text: { type: "plain_text", text: "View" },
            url: draft_url(draft),
            action_id: "view_draft_#{draft.id}"
          }
        }
      end

      { response_type: "ephemeral", blocks: blocks }
    end

    def campaigns_response(team_id, channel_id)
      integration, refused = acting_integration(team_id, channel_id)
      return refused if refused

      workspace = integration.workspace
      campaigns = workspace.campaigns.where(status: :active).order(start_date: :asc).limit(5)

      return { response_type: "ephemeral", text: "No active campaigns found." } if campaigns.empty?

      blocks = [
        { type: "section", text: { type: "mrkdwn", text: "*Active Campaigns*" } },
        { type: "divider" }
      ]

      campaigns.each do |campaign|
        blocks << {
          type: "section",
          text: {
            type: "mrkdwn",
            text: "*#{campaign.title}*\n#{campaign.description&.truncate(100)}\n_#{campaign.start_date&.strftime("%b %d")} - #{campaign.end_date&.strftime("%b %d, %Y")}_"
          }
        }
      end

      { response_type: "ephemeral", blocks: blocks }
    end

    def status_response(team_id, channel_id)
      integration, refused = acting_integration(team_id, channel_id)
      return refused if refused

      workspace = integration.workspace
      integrations = workspace.integrations.where(status: :active)

      status_lines = integrations.map do |int|
        icon = int.token_expired? ? "[!]" : "[OK]"
        "#{icon} *#{int.platform.capitalize}* - Connected"
      end

      {
        response_type: "ephemeral",
        blocks: [
          { type: "section", text: { type: "mrkdwn", text: "*Integration Status*" } },
          { type: "divider" },
          { type: "section", text: { type: "mrkdwn", text: status_lines.join("\n") } }
        ]
      }
    end

    def workspace_response(name, team_id, channel_id, user_id)
      team = Team.find(team_id)
      return integration_not_found_response unless team

      ephemeral(WorkspaceCommand.new(team, channel_id: channel_id, slack_user_id: user_id).call(name))
    end

    def unknown_command_response(subcommand)
      {
        response_type: "ephemeral",
        text: "Unknown command: `#{subcommand}`. Type `/olli help` for available commands."
      }
    end

    def integration_not_found_response
      {
        response_type: "ephemeral",
        text: "olli is not connected to this Slack workspace. Please set it up at #{ENV.fetch("FRONTEND_URL")}/settings?tab=integrations"
      }
    end

    # The connection to act through, or the response that explains why not.
    def acting_integration(team_id, channel_id)
      connection = Team.find(team_id)&.connection_for(channel_id)
      return [nil, integration_not_found_response] unless connection
      return [nil, ephemeral(connection.refusal)] if connection.refusal

      [connection.integration, nil]
    end

    # The compose page is where the web app opens a saved draft.
    def draft_url(draft)
      WebAppLink.to("/compose?draft=#{draft.id}", workspace_id: draft.workspace_id)
    end

    def ephemeral(text)
      { response_type: "ephemeral", text: text }
    end
  end
end
