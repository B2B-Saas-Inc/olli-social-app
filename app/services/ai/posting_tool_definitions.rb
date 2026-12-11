# frozen_string_literal: true

module Ai
  # The avatar's posting-window tools as RubyPi definitions (spec 13.3). Each one
  # calls Ai::PostingTools, which applies the endpoints' flag, policy and services.
  module PostingToolDefinitions
    module_function

    def call(workspace:, user:)
      posting = PostingTools.new(workspace: workspace, user: user)
      [
        ::RubyPi::Tool.define(
          name: "get_posting_windows", description: PostingTools::WINDOWS_DESCRIPTION, category: :calendar,
          parameters: ::RubyPi::Schema.object
        ) { |args| posting.windows(args) },
        ::RubyPi::Tool.define(
          name: "create_posting_window", description: PostingTools::CREATE_DESCRIPTION, category: :calendar,
          parameters: window_schema(required: true)
        ) { |args| posting.create(args) },
        ::RubyPi::Tool.define(
          name: "update_posting_window", description: PostingTools::UPDATE_DESCRIPTION, category: :calendar,
          parameters: window_schema(required: false)
        ) { |args| posting.update(args) },
        ::RubyPi::Tool.define(
          name: "update_posting_settings", description: PostingTools::SETTINGS_DESCRIPTION, category: :calendar,
          parameters: ::RubyPi::Schema.object(
            min_gap_minutes: ::RubyPi::Schema.integer("Minutes to keep between posts, 0 to 720"),
            min_gap_scope: ::RubyPi::Schema.string("What the gap is counted on", enum: ::Posting::Settings::SCOPES),
            outside_window_policy: ::RubyPi::Schema.string("What happens outside a window", enum: ::Posting::Settings::POLICIES)
          )
        ) { |args| posting.update_settings(args) },
        ::RubyPi::Tool.define(
          name: "get_posting_slots", description: PostingTools::SLOTS_DESCRIPTION, category: :calendar,
          parameters: ::RubyPi::Schema.object(
            from: ::RubyPi::Schema.string("First day, YYYY-MM-DD (default: today)"),
            to: ::RubyPi::Schema.string("Last day, YYYY-MM-DD (default: six days after from)"),
            social_account_ids: accounts
          )
        ) { |args| posting.slots(args) },
        ::RubyPi::Tool.define(
          name: "get_next_posting_slot", description: PostingTools::NEXT_SLOT_DESCRIPTION, category: :calendar,
          parameters: ::RubyPi::Schema.object(social_account_ids: accounts)
        ) { |args| posting.next_slot(args) }
      ]
    end

    def accounts
      ::RubyPi::Schema.array(description: "UUIDs of the accounts the post goes to", items: ::RubyPi::Schema.string)
    end

    def window_schema(required:)
      clock = ->(text) { ::RubyPi::Schema.string("#{text}, 24-hour HH:MM", required: required) }
      fields = {
        name: ::RubyPi::Schema.string("Window name, for example Morning", required: required),
        start_time: clock.call("Start"),
        end_time: clock.call("End"),
        days: ::RubyPi::Schema.array(description: "Days it applies: mon, tue, wed, thu, fri, sat, sun",
                                     items: ::RubyPi::Schema.string, required: required),
        platforms: ::RubyPi::Schema.array(description: "Networks that can post in it", required: required,
                                          items: ::RubyPi::Schema.string(enum: SocialAccount::PLATFORMS)),
        timing_mode: ::RubyPi::Schema.string("fixed_times (default) or spread", enum: PostingWindow::TIMING_MODES),
        fixed_times: ::RubyPi::Schema.array(description: "For fixed_times: times posts go out, HH:MM",
                                            items: ::RubyPi::Schema.string),
        max_posts: ::RubyPi::Schema.integer("For spread: up to this many posts, 1 to 20"),
        min_gap_minutes: ::RubyPi::Schema.integer("For spread: at least this many minutes apart"),
        team_id: ::RubyPi::Schema.string("UUID of the only team that may post in it; empty for everyone")
      }
      fields = { posting_window_id: ::RubyPi::Schema.string("UUID of the window", required: true), **fields } unless required
      ::RubyPi::Schema.object(**fields)
    end
  end
end
