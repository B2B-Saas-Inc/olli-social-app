# frozen_string_literal: true

module Agents
  # Plans one person's posts for a week (see WeeklyPlan). It reads what code
  # gathered (Planner::Material) and picks up to the person's number of
  # posts, each with a network, a subject, an angle and the campaign or links
  # it draws on. It writes no posts: PlannerJob hands each planned post to the
  # orchestrator, whose drafts wait in the person's Approvals.
  #
  # Code checks every planned post (network, sources, campaign, count) and
  # Jev checks it has a concrete subject that isn't a repeat (IdeaCheck).
  #
  # Input: { "author_id", "week_of" (ISO date, a Monday), "posts", "platforms" }.
  # Output: { "week_of", "summary", "ideas" => [{ "platform", "goal", "angle",
  #   "reason", "source_ids", "sources", "campaign_id" }] }.
  class Planner < Base
    self.agent_name = "planner"
    self.prompt_name = "agent_planner"
    self.max_iterations = 10
    self.max_cost_usd = BigDecimal("0.40")
    self.default_prompt = <<~PROMPT
      You plan one person's social posts for the coming week. You don't write the posts: a writer drafts
      each one from what you plan, and the person approves every draft before anything goes out.

      Call plan_post once for each post, up to the number asked for. Each post:
      - has one concrete subject, said in a sentence or two in `goal`: an event, a result, a lesson, a
        product change, a customer story or a clear view. Not a broad theme.
      - rests on something in the material: a live campaign, a link the team saved, a new item from their
        feeds, a holiday that matters to their audience, or a note about the company or the author. Cite
        the campaign or links it draws on by their ids. Never invent facts, numbers, names or events.
      - doesn't repeat a subject from the author's recent posts or the posts already waiting.
      Spread the posts across the networks given and across angles. Favour a campaign ending soon.
      If a post is refused, fix what the refusal says or plan a different post.

      If the material holds too little for that many good posts, plan fewer. Planning none is fine.
      Finish with one or two plain sentences for the person: what you planned and why, or what would
      give you more to work with.
    PROMPT

    MAX_GOAL = 600
    MAX_REASON = 300

    # Queues a planner run for +user+'s week, which PlannerJob starts.
    def self.queue(workspace:, user:, week_of:, trigger:)
      run = workspace.agent_runs.create!(
        user: user, agent: agent_name, trigger: trigger, status: "queued",
        input: { "author_id" => user.id, "week_of" => week_of.iso8601 },
        trace_id: SecureRandom.uuid, span_id: SecureRandom.uuid
      )
      PlannerJob.perform_later(run.id)
      run
    end

    def prompt
      <<~TEXT
        Plan #{posts} #{posts == 1 ? "post" : "posts"} for #{author.full_name} (author_id #{author.id}).
        Networks: #{platforms.map { |p| "#{Platforms.spec(p).name} [#{p}]" }.join(", ")}

        Angles you can choose from:
        #{Orchestrator::ANGLES.map { |name, meaning| "- #{name}: #{meaning}" }.join("\n")}

        #{material.to_prompt}
      TEXT
    end

    def tools
      [plan_post_tool]
    end

    def parse_output(content)
      { "week_of" => week_of.iso8601, "summary" => content.to_s.strip, "ideas" => ideas.to_a }
    end

    def material
      @material ||= Material.new(workspace: workspace, author: author, week_of: week_of)
    end

    private

    def author
      @author ||= User.where(id: WorkspaceMembership.active_members.where(workspace_id: workspace.id).select(:user_id))
                      .find(input["author_id"])
    end

    def week_of = Date.iso8601(input["week_of"].to_s)
    def posts = WeeklyPlan.posts(input["posts"])
    def platforms = Array(input["platforms"]).map(&:to_s) & Platforms.supported
    def ideas = @ideas ||= Concurrent::Array.new

    def plan_post_tool
      ::RubyPi::Tool.define(
        name: :plan_post, description: "Adds one post to the week's plan, or says what to change.",
        parameters: ::RubyPi::Schema.object(
          platform: ::RubyPi::Schema.string("The network", enum: Platforms.supported, required: true),
          goal: ::RubyPi::Schema.string("What the post is about, in a sentence or two", required: true),
          angle: ::RubyPi::Schema.string("The angle", enum: Orchestrator::ANGLES.keys, required: true),
          reason: ::RubyPi::Schema.string("Why this post, this week, in one sentence", required: true),
          source_ids: ::RubyPi::Schema.array(description: "Ids of the campaign and links it draws on",
                                             items: ::RubyPi::Schema.string)
        )
      ) do |args|
        plan_post(args.to_h.stringify_keys)
      end
    end

    def plan_post(args)
      idea = normalize(args)
      problem = code_problem(idea)
      record_code_check(idea, problem)
      return { error: problem } if problem

      problem = IdeaCheck.new(goal: idea["goal"], covered: material.covered + ideas.pluck("goal"),
                              ask: method(:ask_jev), trace: trace, subject: idea["platform"]).problem
      return { error: problem } if problem

      ideas << idea
      { planned: ideas.size, left: posts - ideas.size }
    rescue BudgetExceeded => e
      { error: e.message }
    end

    def normalize(args)
      source_ids = Array(args["source_ids"]).map(&:to_s).uniq
      campaign = source_ids.filter_map { |id| material.campaign(id) }.first
      { "platform" => args["platform"].to_s, "goal" => args["goal"].to_s.squish,
        "angle" => args["angle"].to_s, "reason" => args["reason"].to_s.squish,
        "source_ids" => source_ids, "campaign_id" => campaign&.id,
        "sources" => source_ids.filter_map { |id| material.sources[id]&.slice("url", "text") } }.compact
    end

    def code_problem(idea)
      return "The plan already has #{posts} posts." if ideas.size >= posts
      return "Plan for one of: #{platforms.join(", ")}." unless platforms.include?(idea["platform"])
      return "Say what the post is about." if idea["goal"].length < 15
      return "Keep the subject under #{MAX_GOAL} characters." if idea["goal"].length > MAX_GOAL
      return "Say in a sentence why this post fits the week." if idea["reason"].empty?
      return "Keep the reason under #{MAX_REASON} characters." if idea["reason"].length > MAX_REASON
      return "Choose one of the angles listed." unless Orchestrator::ANGLES.key?(idea["angle"])

      unknown = idea["source_ids"] - material.sources.keys
      "These ids aren't in the material: #{unknown.join(", ")}." if unknown.any?
    end

    def record_code_check(idea, problem)
      Ai::Evals.record(suite: "planner_plan", subject: idea["platform"], trace: trace,
                       checks: [Ai::Evals::Check.code(:valid_post, passed: problem.nil?, value: problem)])
    end
  end
end
