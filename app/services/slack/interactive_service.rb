# frozen_string_literal: true

module Slack
  class InteractiveService
    def handle(payload)
      action_type = payload["type"]

      case action_type
      when "block_actions"
        handle_block_actions(payload)
      when "view_submission"
        handle_view_submission(payload)
      when "view_closed"
        handle_view_closed(payload)
      when "shortcut"
        handle_shortcut(payload)
      when "message_action"
        handle_message_action(payload)
      else
        Rails.logger.info("[SlackInteractive] Unhandled action type: #{action_type}")
        {}
      end
    end

    private

    def handle_block_actions(payload)
      actions = payload["actions"] || []

      actions.each do |action|
        action_id = action["action_id"]

        case action_id
        when /^open_draft/
          # Button click to open draft - no server-side handling needed (URL button)
          Rails.logger.info("[SlackInteractive] Draft open button clicked")
        when /^view_draft_/
          Rails.logger.info("[SlackInteractive] Draft view button clicked")
        when "approve_post"
          handle_approve_post(payload, action)
        when "reject_post"
          handle_reject_post(payload, action)
        else
          Rails.logger.info("[SlackInteractive] Unhandled action: #{action_id}")
        end
      end

      {}
    end

    def handle_view_submission(payload)
      callback_id = payload.dig("view", "callback_id")

      case callback_id
      when "schedule_post_modal"
        handle_schedule_post_submission(payload)
      else
        Rails.logger.info("[SlackInteractive] Unhandled view submission: #{callback_id}")
        {}
      end
    end

    def handle_view_closed(payload)
      Rails.logger.info("[SlackInteractive] View closed: #{payload.dig("view", "callback_id")}")
      {}
    end

    def handle_shortcut(payload)
      callback_id = payload["callback_id"]

      case callback_id
      when "create_draft"
        open_create_draft_modal(payload)
      else
        Rails.logger.info("[SlackInteractive] Unhandled shortcut: #{callback_id}")
        {}
      end
    end

    def handle_message_action(payload)
      callback_id = payload["callback_id"]

      case callback_id
      when "save_as_draft"
        save_message_as_draft(payload)
      else
        Rails.logger.info("[SlackInteractive] Unhandled message action: #{callback_id}")
        {}
      end
    end

    def handle_approve_post(payload, action)
      team_id = payload.dig("team", "id")
      integration = find_integration(team_id)
      return unless integration

      draft_id = action.dig("value")
      draft = integration.workspace.drafts.find_by(id: draft_id)

      if draft
        draft.update!(status: :approved) if draft.respond_to?(:status)
        Rails.logger.info("[SlackInteractive] Post approved: #{draft_id}")
      end

      {}
    end

    def handle_reject_post(payload, action)
      team_id = payload.dig("team", "id")
      integration = find_integration(team_id)
      return unless integration

      draft_id = action.dig("value")
      draft = integration.workspace.drafts.find_by(id: draft_id)

      if draft
        draft.update!(status: :rejected) if draft.respond_to?(:status)
        Rails.logger.info("[SlackInteractive] Post rejected: #{draft_id}")
      end

      {}
    end

    def open_create_draft_modal(payload)
      team_id = payload.dig("team", "id")
      integration = find_integration(team_id)
      return {} unless integration

      trigger_id = payload["trigger_id"]
      client = ApiClient.new(integration)

      client.post("views.open", body: {
                    trigger_id: trigger_id,
                    view: {
                      type: "modal",
                      callback_id: "schedule_post_modal",
                      title: { type: "plain_text", text: "Create Draft" },
                      submit: { type: "plain_text", text: "Create" },
                      blocks: [
                        {
                          type: "input",
                          block_id: "content_block",
                          label: { type: "plain_text", text: "Post Content" },
                          element: {
                            type: "plain_text_input",
                            action_id: "content",
                            multiline: true,
                            placeholder: { type: "plain_text", text: "Write your post content..." }
                          }
                        },
                        {
                          type: "input",
                          block_id: "platform_block",
                          label: { type: "plain_text", text: "Platform" },
                          element: {
                            type: "static_select",
                            action_id: "platform",
                            options: [
                              { text: { type: "plain_text", text: "LinkedIn" }, value: "linkedin" },
                              { text: { type: "plain_text", text: "Twitter" }, value: "twitter" }
                            ]
                          }
                        }
                      ]
                    }
                  })

      {}
    end

    def handle_schedule_post_submission(payload)
      team_id = payload.dig("team", "id")
      integration = find_integration(team_id)
      return {} unless integration

      values = payload.dig("view", "state", "values") || {}
      content = values.dig("content_block", "content", "value")
      platform = values.dig("platform_block", "platform", "selected_option", "value")

      integration.workspace.drafts.create!(
        user: integration.user,
        content: content,
        platform: platform || "linkedin",
        source: "slack"
      )

      {}
    end

    def save_message_as_draft(payload)
      team_id = payload.dig("team", "id")
      integration = find_integration(team_id)
      return {} unless integration

      message_text = payload.dig("message", "text")

      integration.workspace.drafts.create!(
        user: integration.user,
        content: message_text,
        platform: "linkedin",
        source: "slack"
      )

      # Respond to the user
      response_url = payload["response_url"]
      if response_url
        Faraday.post(response_url) do |req|
          req.headers["Content-Type"] = "application/json"
          req.body = { text: "Message saved as a draft in olli!", response_type: "ephemeral" }.to_json
        end
      end

      {}
    end

    def find_integration(team_id)
      Integration.where(platform: "slack", status: :active)
                 .find { |i| i.platform_settings&.dig("team_id") == team_id }
    end
  end
end
