# frozen_string_literal: true

module Agents
  # Tests a new version of a writer prompt on real work before the writers
  # get it. Recent briefs given to that network's writer are replayed twice,
  # with the version the writers use now (the baseline) and with the new one,
  # as runs with trigger "eval" that write nothing and cost the workspace
  # nothing. Each pair is compared:
  #
  # - whether each produced a post that passed the writer's checks;
  # - the best post's rank from the writer's own Jev judge (0 to 1);
  # - which best post the author would sooner publish, asked of Jev in both
  #   orders so the order doesn't decide it.
  #
  # The new version passes when at least MIN_CASES briefs were replayed and
  # it fails at most MAX_EXTRA_FAILURES more briefs than the baseline, its
  # mean rank is no more than MAX_RANK_DROP lower, and its posts are
  # preferred at least MIN_PREFERENCE of the time. Agents::PromptGate then
  # lets it through. A failed version can still be accepted by a person.
  class OfflineEval
    class Error < StandardError; end

    CASES = 8
    MIN_CASES = 5
    WINDOW = 60.days
    MAX_EXTRA_FAILURES = 1
    MAX_RANK_DROP = 0.05
    MIN_PREFERENCE = 0.45

    # Starts an eval of +version+ (the released one when nil) and queues it.
    # Returns the PromptEval; an eval of that version that is running or
    # finished is returned as it is.
    def self.start(prompt_name:, version: nil, by: nil)
      raise Error, "#{prompt_name} isn't a prompt that offline evals cover." unless PromptGate.gated?(prompt_name)
      raise Error, "Offline evals need Jev (TYPESAFE_API_KEY)." unless Ai::Jev.enabled?

      candidate = version ? PosthogPromptsService.version(prompt_name, version) : PosthogPromptsService.released(prompt_name)
      raise Error, "PostHog has no version #{version || "released"} of #{prompt_name}." unless candidate

      existing = PromptEval.for_prompt(prompt_name).where.not(status: "errored").find_by(version: candidate["version"])
      return existing if existing

      record = PromptEval.create!(prompt_name: prompt_name, version: candidate["version"],
                                  baseline_version: served_version(prompt_name), started_by: by)
      PromptEvalJob.perform_later(record.id)
      record
    end

    # The version the writers get now; nil for the code's default.
    def self.served_version(prompt_name)
      served = PromptGate.serve(prompt_name, PosthogPromptsService.released(prompt_name)) do |number|
        PosthogPromptsService.version(prompt_name, number)
      end
      served&.fetch("version", nil)
    end

    def self.max_usd
      Budget.env_usd("AGENTS_EVAL_MAX_USD", 10)
    end

    def initialize(record)
      @record = record
      @spent = record.cost_usd.to_d
      @trace = Ai::Observability::Trace.new(distinct_id: record.started_by_id&.to_s || "olli", feature: "prompt_eval",
                                            trace_id: SecureRandom.uuid)
    end

    def call
      started = monotonic
      candidate = prompt(@record.version)
      baseline = @record.baseline_version ? prompt(@record.baseline_version) : { "template" => nil, "version" => nil }
      cases(candidate, baseline)
      finish(started)
    rescue Error, BudgetExceeded => e
      @record.update!(status: "errored", error: e.message, finished_at: Time.current, cost_usd: @spent)
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { prompt_eval_id: @record.id })
      @record.update!(status: "errored", error: "#{e.class.name}: #{e.message}".truncate(2000),
                      finished_at: Time.current, cost_usd: @spent)
    end

    # Recent briefs for this network, one per goal and workspace, whose
    # workspace still has agents on and whose author is still a member.
    def source_runs
      runs = AgentRun.where(agent: PlatformWriter.agent_name, status: "succeeded").where.not(trigger: "eval")
                     .where(created_at: WINDOW.ago..).where("input->>'platform' = ?", platform)
                     .order(created_at: :desc).limit(CASES * 5).includes(:workspace)
      runs.each_with_object([]) do |run, picked|
        break picked if picked.size == CASES
        next if picked.any? { |other| other.workspace_id == run.workspace_id && other.input["goal"] == run.input["goal"] }
        next unless Control.allowed?(PlatformWriter.agent_name, run.workspace)
        next unless run.workspace.workspace_memberships.active_members.exists?(user_id: run.input["author_id"])

        picked << run
      end
    end

    # Asks Jev and counts what it cost against the eval's limit.
    def ask_jev(state:, questions:)
      result = Ai::Jev::Client.new.ask(state: state, questions: questions, trace: @trace, span_name: "prompt_eval_compare")
      @spent += result.cost_usd.to_d
      result
    end

    private

    def platform
      Platforms.supported.find { |name| Platforms.spec(name).prompt_name == @record.prompt_name }
    end

    def prompt(number)
      PosthogPromptsService.version(@record.prompt_name, number) ||
        raise(Error, "PostHog has no version #{number} of #{@record.prompt_name}.")
    end

    def cases(candidate, baseline)
      done = @record.cases.pluck("source_run_id")
      source_runs.each do |run|
        next if done.include?(run.id)
        raise BudgetExceeded, "The eval reached its $#{self.class.max_usd} limit." if @spent >= self.class.max_usd

        row = replay_case(run, baseline, candidate)
        @record.update!(cases: @record.cases + [row], cost_usd: @spent)
      end
    end

    def replay_case(run, baseline, candidate)
      base = replay(run, baseline)
      cand = replay(run, candidate)
      { "source_run_id" => run.id, "workspace_id" => run.workspace_id, "goal" => run.input["goal"].to_s.truncate(200),
        "baseline" => arm(base), "candidate" => arm(cand), "preference" => Comparison.new(self, run).call(base, cand) }
    rescue Halted => e
      { "source_run_id" => run.id, "workspace_id" => run.workspace_id, "skipped" => e.message }
    end

    def replay(run, version)
      result = PlatformWriter.run(workspace: run.workspace, user: run.user, input: run.input, trigger: "eval",
                                  prompt_override: version)
      @spent += result.cost_usd.to_d
      result
    end

    def arm(run)
      output = run.output.to_h
      candidates = Array(output["candidates"])
      { "run_id" => run.id, "status" => run.status, "kept" => candidates.size, "rejected" => output["rejected"].to_i,
        "best_rank" => candidates.first&.dig("rank"), "asked" => output["needs_detail"].present?,
        "best" => candidates.first&.dig("text"), "cost_usd" => run.cost_usd.to_f }
    end

    def finish(started)
      summary = Verdict.new(@record.cases).summary
      @record.update!(status: summary["passed"] ? "passed" : "failed", summary: summary, cost_usd: @spent,
                      finished_at: Time.current)
      Ai::Observability.span(trace: @trace, name: "prompt_eval:#{@record.prompt_name}", latency: monotonic - started,
                             input: { version: @record.version, baseline_version: @record.baseline_version },
                             output: summary)
      Rails.logger.info("[OfflineEval] #{@record.prompt_name} v#{@record.version}: #{@record.status}")
    end

    def monotonic = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end
