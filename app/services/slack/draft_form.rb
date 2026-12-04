# frozen_string_literal: true

module Slack
  # The modal behind the "create draft" shortcut. A global shortcut comes from no
  # channel, so while several workspaces are connected the form asks which one.
  module DraftForm
    CHOOSE_WORKSPACE = "olli is connected to more than one workspace here. Close this form, open it again " \
                       "and choose one."
    WORKSPACE_GONE = "That workspace is no longer connected to Slack. Close this form and open it again."

    # The picker is added when more than one connection is offered to it.
    def self.view(pick_from: [])
      picker = pick_from.any? ? [workspace_picker(pick_from)] : []

      {
        type: "modal",
        callback_id: "schedule_post_modal",
        title: { type: "plain_text", text: "Create Draft" },
        submit: { type: "plain_text", text: "Create" },
        blocks: picker + [content_block, platform_block]
      }
    end

    # The connection a submitted form acts through. The form has no picker while
    # only one workspace is connected.
    def self.connection_for(team, values)
      chosen = values.dig("workspace_block", "workspace", "selected_option", "value")
      return team.connection_in(chosen) || team.refusing(WORKSPACE_GONE) if chosen
      return team.refusing(CHOOSE_WORKSPACE) if team.shared?

      team.connections.first
    end

    # Slack limits a menu to 100 options and an option's text to 75 characters.
    def self.workspace_picker(connections)
      options = connections.first(100).map do |connection|
        workspace = connection.integration.workspace
        { text: { type: "plain_text", text: workspace.name.truncate(75) }, value: workspace.id }
      end

      {
        type: "input",
        block_id: "workspace_block",
        label: { type: "plain_text", text: "olli workspace" },
        element: { type: "static_select", action_id: "workspace", options: options }
      }
    end

    def self.content_block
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
      }
    end

    def self.platform_block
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
    end
    private_class_method :workspace_picker, :content_block, :platform_block
  end
end
