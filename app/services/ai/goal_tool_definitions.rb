# frozen_string_literal: true

module Ai
  # The avatar's goal, streak and next-action tools as RubyPi definitions
  # (spec 13.3). Each one calls Ai::GoalTools, which applies the endpoints'
  # flag and keeps everything to the caller's own goals.
  module GoalToolDefinitions
    module_function

    def call(workspace:, user:)
      tools = GoalTools.new(workspace: workspace, user: user)
      [
        define("get_my_goals", GoalTools::GOALS_DESCRIPTION, ::RubyPi::Schema.object) { |args| tools.goals(args) },
        define("create_my_goal", GoalTools::CREATE_DESCRIPTION, goal_schema(required: true)) { |args| tools.create(args) },
        define("update_my_goal", GoalTools::UPDATE_DESCRIPTION, update_schema) { |args| tools.update(args) },
        define("get_my_streak", GoalTools::STREAK_DESCRIPTION, ::RubyPi::Schema.object) { |args| tools.streak(args) },
        define("get_my_next_actions", GoalTools::NEXT_ACTIONS_DESCRIPTION, ::RubyPi::Schema.object) { |args| tools.next_actions(args) }
      ]
    end

    def define(name, description, parameters, &)
      ::RubyPi::Tool.define(name: name, description: description, category: :goals, parameters: parameters, &)
    end

    def goal_schema(required:)
      fields = {
        target: ::RubyPi::Schema.integer("How many posts, requests or impressions", required: required),
        period: ::RubyPi::Schema.string("week or month (impressions goals are monthly)", enum: Goal::PERIODS, required: required)
      }
      fields[:kind] = ::RubyPi::Schema.string("What the goal counts", enum: Goal::KINDS, required: true) if required
      ::RubyPi::Schema.object(**fields)
    end

    def update_schema
      ::RubyPi::Schema.object(
        goal_id: ::RubyPi::Schema.string("The goal's id, from get_my_goals", required: true),
        target: ::RubyPi::Schema.integer("The new target"),
        period: ::RubyPi::Schema.string("week or month (impressions goals are monthly)", enum: Goal::PERIODS),
        archive: ::RubyPi::Schema.boolean("true to remove the goal")
      )
    end
  end
end
