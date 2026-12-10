# frozen_string_literal: true

module Slack
  class InteractiveService
    AMPLIFY_OPEN = "amplify_open"
    AMPLIFY_LINK = "amplify_link"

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
        when AMPLIFY_OPEN
          open_amplify_form(payload, action)
        when AMPLIFY_LINK
          Rails.logger.info("[SlackInteractive] Amplification link clicked")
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
      when AmplifyForm::CALLBACK_ID
        handle_amplify_submission(payload)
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
      team = find_team(payload)
      return {} unless team

      trigger_id = payload["trigger_id"]
      usable = team.connections.reject(&:refusal)
      if usable.empty?
        connection = team.connections.first
        return open_notice(connection.integration, trigger_id, connection.refusal)
      end

      view = DraftForm.view(pick_from: team.shared? ? usable : [])
      ApiClient.new(usable.first.integration).post("views.open", body: { trigger_id: trigger_id, view: view })

      {}
    end

    def handle_schedule_post_submission(payload)
      team = find_team(payload)
      return {} unless team

      values = payload.dig("view", "state", "values") || {}
      connection = DraftForm.connection_for(team, values)
      # Slack shows this under the field and keeps the modal, and the text, open.
      return { response_action: "errors", errors: { content_block: connection.refusal } } if connection.refusal

      integration = connection.integration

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

    def open_amplify_form(payload, action)
      connection = find_connection(payload)
      return {} unless connection
      return reply(payload, connection.refusal) if connection.refusal

      AmplifyHandler.new(connection.integration).open(payload, action["value"])
    end

    def handle_amplify_submission(payload)
      team = find_team(payload)
      team ? AmplifyHandler.submit(team, payload) : {}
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

    # An org-wide install can send team: null; the clicker's team_id still names it.
    def find_team(payload)
      Team.find(payload.dig("team", "id") || payload.dig("user", "team_id"))
    end

    def find_connection(payload)
      find_team(payload)&.connection_for(payload.dig("channel", "id"))
    end
  end
end
