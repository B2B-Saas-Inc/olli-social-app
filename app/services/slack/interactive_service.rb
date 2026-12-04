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
      connection = find_connection(payload)
      return unless connection
      return reply(payload, connection.refusal) if connection.refusal

      draft_id = action.dig("value")
      draft = connection.integration.workspace.drafts.find_by(id: draft_id)

      if draft
        draft.update!(status: :approved) if draft.respond_to?(:status)
        Rails.logger.info("[SlackInteractive] Post approved: #{draft_id}")
      end

      {}
    end

    def handle_reject_post(payload, action)
      connection = find_connection(payload)
      return unless connection
      return reply(payload, connection.refusal) if connection.refusal

      draft_id = action.dig("value")
      draft = connection.integration.workspace.drafts.find_by(id: draft_id)

      if draft
        draft.update!(status: :rejected) if draft.respond_to?(:status)
        Rails.logger.info("[SlackInteractive] Post rejected: #{draft_id}")
      end

      {}
    end

    def open_create_draft_modal(payload)
      connection = find_connection(payload)
      return {} unless connection

      trigger_id = payload["trigger_id"]
      return open_notice(connection.integration, trigger_id, connection.refusal) if connection.refusal

      client = ApiClient.new(connection.integration)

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
      connection = find_connection(payload)
      return {} unless connection
      # Slack shows this under the field and keeps the modal, and the text, open.
      return { response_action: "errors", errors: { content_block: connection.refusal } } if connection.refusal

      integration = connection.integration

      values = payload.dig("view", "state", "values") || {}
      content = values.dig("content_block", "content", "value")
      platform = values.dig("platform_block", "platform", "selected_option", "value")

      integration.workspace.drafts.create!(
        user: integration.user,
        content: content,
        platform: platform || "linkedin"
      )

      {}
    end

    def save_message_as_draft(payload)
      connection = find_connection(payload)
      return {} unless connection
      return reply(payload, connection.refusal) if connection.refusal

      integration = connection.integration

      message_text = payload.dig("message", "text")

      integration.workspace.drafts.create!(
        user: integration.user,
        content: message_text,
        platform: "linkedin"
      )

      reply(payload, "Message saved as a draft in olli!")
    end

    # Tells only the person who acted, leaving the message they acted on alone.
    # A reply that cannot be delivered does not fail the request.
    def reply(payload, text)
      response_url = payload["response_url"]
      return {} unless response_url

      Faraday.post(response_url) do |req|
        req.headers["Content-Type"] = "application/json"
        req.body = { response_type: "ephemeral", replace_original: false, text: text }.to_json
      end

      {}
    rescue Faraday::Error => e
      Rails.logger.warn("[SlackInteractive] Could not reply: #{e.class}: #{e.message}")
      {}
    end

    # A global shortcut has no response URL, so the text goes in a modal.
    def open_notice(integration, trigger_id, text)
      ApiClient.new(integration).post("views.open", body: {
                                        trigger_id: trigger_id,
                                        view: {
                                          type: "modal",
                                          title: { type: "plain_text", text: "olli" },
                                          close: { type: "plain_text", text: "Close" },
                                          blocks: [{ type: "section", text: { type: "mrkdwn", text: text } }]
                                        }
                                      })
      {}
    rescue ApiClient::SlackApiError, Faraday::Error, JSON::ParserError => e
      Rails.logger.warn("[SlackInteractive] Could not open a notice: #{e.class}: #{e.message}")
      {}
    end

    def find_connection(payload)
      Connection.for_team(payload.dig("team", "id"))
    end
  end
end
