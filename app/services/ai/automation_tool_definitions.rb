# frozen_string_literal: true

module Ai
  # The avatar's automation tools as RubyPi definitions (spec 13.3). Each calls
  # Ai::AutomationTools, which applies the endpoints' flag, policy and services.
  # Deleting an automation and rotating its secret are not offered here.
  module AutomationToolDefinitions
    module_function

    # Turning one on waits for the user's confirmation, held with waiting posts (PendingPublication).
    def call(workspace:, user:, conversation: nil, turn: nil)
      pending = PendingPublication.new(conversation: conversation, turn: turn) if conversation && turn
      tools = AutomationTools.new(workspace: workspace, user: user, pending: pending)
      [
        ::RubyPi::Tool.define(
          name: "get_automations", description: AutomationTools::LIST_DESCRIPTION, category: :automations,
          parameters: ::RubyPi::Schema.object(automation_id: ::RubyPi::Schema.string("UUID of one automation to read"))
        ) { |args| tools.list(args) },
        ::RubyPi::Tool.define(
          name: "create_automation", description: AutomationTools::CREATE_DESCRIPTION, category: :automations,
          parameters: writable(required_name: true)
        ) { |args| tools.create(args) },
        ::RubyPi::Tool.define(
          name: "update_automation", description: AutomationTools::UPDATE_DESCRIPTION, category: :automations,
          parameters: writable(id: true)
        ) { |args| tools.update(args) },
        ::RubyPi::Tool.define(
          name: "enable_automation", description: AutomationTools::ENABLE_DESCRIPTION, category: :automations,
          parameters: ::RubyPi::Schema.object(automation_id: id)
        ) { |args| tools.enable(args) },
        ::RubyPi::Tool.define(
          name: "disable_automation", description: AutomationTools::DISABLE_DESCRIPTION, category: :automations,
          parameters: ::RubyPi::Schema.object(automation_id: id)
        ) { |args| tools.disable(args) },
        ::RubyPi::Tool.define(
          name: "test_automation", description: AutomationTools::TEST_DESCRIPTION, category: :automations,
          parameters: ::RubyPi::Schema.object(automation_id: id)
        ) { |args| tools.test(args) },
        ::RubyPi::Tool.define(
          name: "get_automation_runs", description: AutomationTools::RUNS_DESCRIPTION, category: :automations,
          parameters: ::RubyPi::Schema.object(
            automation_id: id, limit: ::RubyPi::Schema.integer("Max runs, newest first (default: 10, max: 50)")
          )
        ) { |args| tools.runs(args) }
      ]
    end

    def id = ::RubyPi::Schema.string("UUID of the automation", required: true)

    def writable(id: false, required_name: false)
      properties = {
        name: ::RubyPi::Schema.string("Its name", required: required_name),
        trigger_type: ::RubyPi::Schema.string("What starts it", enum: Automation::TRIGGER_TYPES, required: required_name),
        rss_feed_id: ::RubyPi::Schema.string("UUID of the RSS feed, for rss_item"),
        studio_template_id: ::RubyPi::Schema.string("UUID of the Studio template the image is made from"),
        campaign_id: ::RubyPi::Schema.string("UUID of the campaign the post is written from"),
        prompt_mode: ::RubyPi::Schema.string("rotate: each of the campaign's prompts in turn; first: its first prompt only",
                                             enum: Automation::PROMPT_MODES),
        social_account_ids: ::RubyPi::Schema.array(description: "UUIDs of the connected accounts it posts to",
                                                   items: ::RubyPi::Schema.string("UUID of a connected account")),
        schedule_mode: ::RubyPi::Schema.string("When the post goes out", enum: Automation::SCHEDULE_MODES),
        hold_for_approval: ::RubyPi::Schema.boolean("Save the post as a draft waiting for an admin instead of scheduling it")
      }
      properties = { automation_id: AutomationToolDefinitions.id }.merge(properties) if id
      ::RubyPi::Schema.object(**properties)
    end
  end
end
