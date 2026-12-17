# frozen_string_literal: true

module Agents
  # Suggests when each of a few drafts should go out. Code works out the
  # times it may choose from (Scheduler::Candidates: the open posting slots,
  # holidays, how past posts did at each time); the model weighs them against
  # the post and the workspace's insights and picks one, with a reason that
  # passes SuggestionCheck. The time is saved on the draft as a suggestion:
  # nothing is scheduled. A person schedules the draft from Compose, where the
  # suggested time is filled in.
  #
  # Input: { "draft_ids" => [...] } — at most MAX_DRAFTS drafts that name a network.
  class Scheduler < Base
    self.agent_name = "scheduler"
    self.prompt_name = "agent_scheduler"
    self.max_iterations = 10
    self.max_cost_usd = BigDecimal("0.50")
    self.default_prompt = <<~PROMPT
      You pick when social posts should go out. You suggest a time for each draft; a person schedules it.

      For each draft, call candidate_times, then suggest_time with one of the times it returned, exactly as
      given. Work on all the drafts in the same turn. Choose by these, in order:
      1. Avoid a holiday unless the post is about it.
      2. If the post is about something time-sensitive (news, an event, a launch date), go soon.
      3. Prefer a day and time of day whose findings show a lift of at least 0.2 from 5 or more posts, and
         avoid ones with a lift of -0.2 or lower. The insights say the same in words.
      4. Spread an author's posts: avoid a day where they already post when another good day is open.
      5. Otherwise, the soonest weekday morning or midday.

      The reason is one plain sentence for the person, about this time only, using only what the candidate
      shows, for example: "Tuesday mornings have done best on LinkedIn (about 30% more engagement, 8 posts)."
      or "The soonest weekday morning, and Thursday is Thanksgiving." Never say a time will cause results.

      If suggest_time refuses a time, pick another. If a draft has no candidate times, say so and move on.
      End with one plain sentence per draft: when, and why.
    PROMPT

    MAX_DRAFTS = 10

    # Drafts the agent may time: in the workspace, with a network.
    def self.timeable(workspace, ids)
      workspace.drafts.where(id: Array(ids).first(MAX_DRAFTS)).where.not(platform: [nil, ""])
    end

    def prompt
      <<~TEXT
        Suggest a time for each of these drafts. Times are in #{workspace.tz.tzinfo.name}.

        Drafts:
        #{draft_lines}

        Insights about this workspace's posts:
        #{insight_lines}
      TEXT
    end

    def tools
      [candidate_times_tool, suggest_time_tool]
    end

    def parse_output(content)
      ids = drafts.map(&:id)
      done = suggested.keys
      Ai::Evals.record(suite: "scheduler_coverage", trace: trace, checks: [
                         Ai::Evals::Check.code(:every_draft_timed, passed: (ids - done).empty?, value: (ids - done).size)
                       ])
      { "summary" => content.to_s.strip, "suggested" => suggested.values, "skipped" => ids - done }
    end

    private

    def drafts
      @drafts ||= self.class.timeable(workspace, input["draft_ids"]).includes(:user, :campaign).to_a
    end

    def suggested = @suggested ||= Concurrent::Map.new
    def candidates = @candidates ||= Concurrent::Map.new

    def performance
      @performance ||= PostMetrics::Performance.new(workspace).call
    end

    def draft_lines
      return "None." if drafts.empty?

      drafts.map do |draft|
        campaign = draft.campaign ? ", campaign #{draft.campaign.name}" : ""
        "- #{draft.id}: #{Platforms.spec(draft.platform).name}, by #{draft.user.full_name}#{campaign}. " \
          "\"#{draft.content.to_s.squish.truncate(300)}\""
      end.join("\n")
    end

    def insight_lines
      notes = workspace.context_entries.current.where(kind: "insight").order(created_at: :desc).limit(10)
      return "None yet." if notes.empty?

      notes.map { |note| "- #{note.body.squish}" }.join("\n")
    end

    def candidate_times_tool
      ::RubyPi::Tool.define(
        name: :candidate_times,
        description: "Lists the times a draft may go out in the next two weeks, with each time's holiday, " \
                     "how past posts did then, and how many posts the author already has that day.",
        parameters: ::RubyPi::Schema.object(draft_id: ::RubyPi::Schema.string("The draft", required: true))
      ) do |args|
        draft = drafts.find { |candidate| candidate.id == args[:draft_id] }
        next { error: "That draft isn't one of the drafts to time." } unless draft

        list = candidates_for(draft)
        next { times: [], note: "No open time in the next two weeks." } if list.empty?

        { times: list }
      end
    end

    def suggest_time_tool
      ::RubyPi::Tool.define(
        name: :suggest_time, description: "Saves a suggested time on a draft. Nothing is scheduled.",
        parameters: ::RubyPi::Schema.object(
          draft_id: ::RubyPi::Schema.string("The draft", required: true),
          at: ::RubyPi::Schema.string("One of the times from candidate_times, exactly as given", required: true),
          reason: ::RubyPi::Schema.string("One sentence for the person on why this time", required: true)
        )
      ) do |args|
        suggest(args.to_h.stringify_keys)
      end
    end

    def candidates_for(draft)
      candidates[draft.id] = Candidates.new(draft: draft, performance: performance, taken: taken_times).call
    end

    def taken_times
      suggested.values.map { |row| Time.iso8601(row["at"]) }
    end

    def suggest(args)
      draft = drafts.find { |candidate| candidate.id == args["draft_id"] }
      return { error: "That draft isn't one of the drafts to time." } unless draft

      candidate = Array(candidates[draft.id]).find { |row| row["at"] == args["at"] }
      problem = suggestion_problem(draft, candidate, args)
      record_choice(draft, problem)
      return { error: problem } if problem

      save(draft, candidate, args["reason"].to_s.strip)
    end

    # Code checks first, then SuggestionCheck.
    def suggestion_problem(draft, candidate, args)
      return "Call candidate_times for this draft, then pick one of its times exactly." unless candidate
      return "That draft already has a time; leave it." if suggested.key?(draft.id)
      if taken_times.any? { |at| (at - Time.iso8601(candidate["at"])).abs < gap }
        return "Another draft was just given a time close to this; pick another."
      end
      if candidate["holiday"] && draft.content.to_s.downcase.exclude?(candidate["holiday"].downcase)
        return "That is #{candidate["holiday"]}. Pick another time unless the post is about it."
      end

      SuggestionCheck.new(reason: args["reason"], candidate: candidate, trace: trace, subject: draft.id,
                          ask: ->(**opts) { ask_jev(**opts) }).problem
    end

    def save(draft, candidate, reason)
      suggestion = { "at" => candidate["at"], "reason" => reason, "agent_run_id" => run_record.id,
                     "holiday" => candidate["holiday"] }.compact
      draft.update_columns(schedule_suggestion: suggestion, updated_at: Time.current)
      suggested[draft.id] = { "draft_id" => draft.id, "at" => candidate["at"], "local" => candidate["local"],
                              "reason" => reason }
      { saved: draft.id, at: candidate["local"] }
    end

    def gap = [::Posting::Settings.new(workspace).min_gap_minutes, 15].max.minutes

    def record_choice(draft, problem)
      Ai::Evals.record(suite: "scheduler_choice", subject: draft.id, trace: trace,
                       checks: [Ai::Evals::Check.code(:valid_time, passed: problem.nil?, value: problem)])
    end
  end
end
