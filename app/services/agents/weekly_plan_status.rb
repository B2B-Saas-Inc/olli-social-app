# frozen_string_literal: true

module Agents
  # A weekly plan as its author sees it: the planner run's summary and each
  # planned post with how far it has got.
  #
  # A post's state:
  # - writing: its orchestrator run hasn't finished.
  # - waiting, approved, turned_down: its draft's approval state.
  # - drafted: a plain draft (where agents may only draft).
  # - needs_detail: the writer asked for something; question says what.
  # - removed: its draft was deleted.
  # - not_written: the run stopped or failed, or the post was never queued.
  module WeeklyPlanStatus
    module_function

    # The drafts the plan's posts became.
    def drafts(plan)
      orchestrators = plan.child_runs.where(agent: Orchestrator.agent_name).select(:id)
      writers = AgentRun.where(parent_run_id: orchestrators).select(:id)
      plan.workspace.drafts.where(agent_run_id: writers)
    end

    def as_json(plan)
      return nil unless plan

      output = plan.output.to_h
      runs = plan.child_runs.where(agent: Orchestrator.agent_name).index_by(&:id)
      draft_ids = runs.values.flat_map { |run| Array(run.output.to_h["drafts"]).pluck("draft_id") }.compact
      drafts = plan.workspace.drafts.where(id: draft_ids).index_by(&:id)
      { id: plan.id, week_of: output["week_of"] || plan.input.to_h["week_of"], status: plan.status,
        summary: output["summary"].presence, skipped: output["skipped"].presence,
        error: (plan.status == "failed" ? "Olli couldn't plan this week." : plan.error.presence),
        created_at: plan.created_at.iso8601,
        posts: Array(output["ideas"]).map { |idea| post_json(idea, runs, drafts) } }
    end

    def post_json(idea, runs, drafts)
      run = runs[idea["orchestrator_run_id"]]
      draft = run && drafts[Array(run.output.to_h["drafts"]).first&.dig("draft_id")]
      { platform: idea["platform"], goal: idea["goal"], angle: idea["angle"], reason: idea["reason"],
        campaign_id: idea["campaign_id"], draft_id: draft&.id,
        question: run && Array(run.output.to_h["needs_detail"]).first&.dig("question"),
        state: state(idea, run, draft) }
    end

    def state(idea, run, draft)
      return draft_state(draft) if draft
      return idea.key?("orchestrator_run_id") ? "not_written" : "writing" unless run
      return "writing" unless run.finished?
      return "needs_detail" if Array(run.output.to_h["needs_detail"]).any?
      return "removed" if Array(run.output.to_h["drafts"]).any?

      "not_written"
    end

    def draft_state(draft)
      case draft.approval_state
      when "waiting" then "waiting"
      when "approved" then "approved"
      when "rejected" then "turned_down"
      else "drafted"
      end
    end
  end
end
