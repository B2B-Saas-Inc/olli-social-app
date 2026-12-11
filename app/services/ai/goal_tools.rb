# frozen_string_literal: true

module Ai
  # The avatar's goal, streak and next-action tools (spec 9, 13.3). They act
  # only as the person talking to the avatar, through what /me/goals,
  # /me/streak and /me/next_actions use: the goals module flag, GoalPolicy,
  # Goal and the Goals services. Goal edits run directly and say what they did.
  class GoalTools
    GOALS_DESCRIPTION = "List the caller's own goals with progress this period: the target as a sentence, how far " \
                        "along it is, whether it is met, the days left and what counted. Goals are personal: nobody " \
                        "else can see them, and meeting one earns no points."
    CREATE_DESCRIPTION = "Add a personal goal for the caller. kind: publish_posts (posts of theirs that publish), " \
                         "join_amplifications (amplification requests they join) or reach_impressions (impressions " \
                         "on their posts in a calendar month). period: week (Monday to Sunday in the workspace's time " \
                         "zone) or month; impressions goals are monthly."
    UPDATE_DESCRIPTION = "Change one of the caller's goals: its target or period. Give archive: true to remove it."
    STREAK_DESCRIPTION = "The caller's weekly streak: weeks in a row with at least one of their posts published, " \
                         "the longest run, the last 12 weeks, and when this week ends."
    NEXT_ACTIONS_DESCRIPTION = "Up to three things the caller should do next, most pressing first, each with the " \
                               "reason, the button's label, the page it opens and any points it earns."

    def initialize(workspace:, user:)
      @workspace = workspace
      @user = user
    end

    def goals(_input = {})
      gate || { goals: Goal.for_person(@workspace, @user).active.order(:created_at).map { |goal| progress(goal) } }
    end

    def create(input)
      return gate if gate

      input = input.to_h.symbolize_keys
      goal = Goal.new(workspace: @workspace, user: @user, **input.slice(:kind, :target, :period))
      return failure(goal.errors.full_messages.first) unless goal.save

      track(goal)
      { success: true, message: "Goal added: #{goal.sentence}.", goal: progress(goal) }
    end

    def update(input)
      return gate if gate

      input = input.to_h.symbolize_keys
      goal = Goal.for_person(@workspace, @user).active.find_by(id: input[:goal_id])
      return failure("No goal of yours has that id.") unless goal
      return archive(goal) if input[:archive]
      return failure(goal.errors.full_messages.first) unless goal.update(input.slice(:target, :period))

      { success: true, message: "Goal changed: #{goal.sentence}.", goal: progress(goal) }
    end

    def streak(_input = {})
      gate || { streak: ::Goals::Streak.new(@workspace, @user).as_json }
    end

    def next_actions(_input = {})
      gate || { next_actions: ::Goals::NextActions.new(@workspace, @user).call }
    end

    private

    def gate
      FeatureGate.new(workspace: @workspace, user: @user).module_refusal(:goals) ||
        (failure("You need to be a member of this workspace to have goals here.") unless @user&.member_of?(@workspace))
    end

    def archive(goal)
      goal.archive!
      { success: true, message: "Goal removed: #{goal.sentence}." }
    end

    def progress(goal)
      ::Goals::Progress.new(goal).as_json
    end

    def track(goal)
      PosthogService.capture(distinct_id: @user.id, event: "goal_created",
                             properties: { workspace_id: @workspace.id, kind: goal.kind, period: goal.period })
    rescue StandardError
      nil
    end

    def failure(message)
      { success: false, error: message }
    end
  end
end
