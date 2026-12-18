# frozen_string_literal: true

module Agents
  # Runs a queued planner run (see Planner.queue), then queues one
  # orchestrator run per planned post, a few minutes apart. The orchestrator
  # runs are children of the plan, so the plan can show each post's state and
  # its author hears once when they are all done (OrchestratorJob).
  #
  # The week is skipped, with the reason on the run, when the person has no
  # network to post to or already has as many agent posts waiting as the plan
  # would add.
  class PlannerJob < ApplicationJob
    queue_as :default

    STAGGER = 3.minutes

    def perform(agent_run_id)
      record = AgentRun.find_by(id: agent_run_id, agent: Planner.agent_name, status: "queued")
      return unless record

      membership = record.workspace.workspace_memberships.active_members.find_by(user_id: record.user_id)
      return skip(record, "You're no longer a member of this workspace.") unless membership

      input = plan_input(record, membership)
      problem = skip_reason(record, input)
      return skip(record, problem) if problem

      record.update!(input: input)
      run = Planner.run(workspace: record.workspace, user: record.user, input: input, trigger: record.trigger,
                        record: record)
      queue_posts(run) if run.status == "succeeded"
    rescue Halted, BudgetExceeded, UsageEnforcementService::QuotaExceededError => e
      Rails.logger.info("[Agents] Planner run #{agent_run_id} not started: #{e.message}")
    end

    private

    def plan_input(record, membership)
      settings = WeeklyPlan.settings(membership)
      record.input.to_h.merge("posts" => settings["posts"], "platforms" => WeeklyPlan.platforms_for(membership))
    end

    def skip_reason(record, input)
      if input["platforms"].empty?
        networks = Platforms.supported.map { |platform| Platforms.spec(platform).name }
        return "Connect your own #{networks.to_sentence(two_words_connector: " or ", last_word_connector: " or ")} " \
               "account, and Olli can plan your week."
      end

      waiting = record.workspace.drafts.waiting_for_approval.agent_written.where(user_id: record.user_id).count
      return nil if waiting < input["posts"]

      "You still have #{waiting} #{waiting == 1 ? "post" : "posts"} from Olli waiting in Approvals, " \
        "so this week has no new ones."
    end

    def skip(record, reason)
      record.update!(status: "succeeded", output: { "week_of" => record.input["week_of"], "skipped" => reason,
                                                    "ideas" => [] },
                     started_at: Time.current, finished_at: Time.current)
    end

    def queue_posts(run)
      ideas = run.output["ideas"].each_with_index.map do |idea, i|
        idea.merge("orchestrator_run_id" => queue_post(run, idea, wait: STAGGER * i)&.id)
      end
      run.update!(output: run.output.merge("ideas" => ideas))
    end

    def queue_post(run, idea, wait:)
      brief = Brief.from(workspace: run.workspace, user: run.user, params: brief_params(run, idea))
      Orchestrator.queue(workspace: run.workspace, user: run.user, brief: brief, trigger: run.trigger, parent: run,
                         wait: wait)
    rescue Brief::Invalid => e
      Rails.logger.warn("[Agents] Planned post not queued (plan #{run.id}): #{e.message}")
      nil
    end

    def brief_params(run, idea)
      { "goal" => idea["goal"], "platforms" => [idea["platform"]], "author_ids" => [run.user_id],
        "campaign_id" => idea["campaign_id"], "sources" => idea["sources"].to_a.first(Brief::MAX_SOURCES),
        "angle" => "#{idea["angle"]}: #{Orchestrator::ANGLES[idea["angle"]]}" }
    end
  end
end
