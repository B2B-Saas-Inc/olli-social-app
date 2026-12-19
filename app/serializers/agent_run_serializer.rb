# frozen_string_literal: true

class AgentRunSerializer
  include JSONAPI::Serializer

  attributes :id, :agent, :trigger, :status, :input, :output, :error, :user_id, :parent_run_id, :cost_usd,
             :started_at, :finished_at, :created_at

  attribute :cost_usd do |run|
    run.cost_usd&.to_f
  end

  # The writer runs under an orchestrator run, without their full output.
  attribute :steps, if: proc { |_run, params| params&.dig(:steps) } do |run|
    run.child_runs.order(:created_at).map do |child|
      { id: child.id, agent: child.agent, status: child.status, error: child.error,
        platform: child.input["platform"], author_id: child.input["author_id"], cost_usd: child.cost_usd&.to_f,
        created_at: child.created_at }
    end
  end

  # The name of each author the brief writes as, by id, so a run that writes
  # for several people can say whose post is whose.
  attribute :authors, if: proc { |_run, params| params&.dig(:steps) } do |run|
    ids = Array(run.input["author_ids"]) | run.child_runs.filter_map { |child| child.input["author_id"] }
    User.where(id: ids).to_h { |user| [user.id, user.full_name] }
  end

  # The text of each draft the run saved, as it is now (a person may have
  # edited it), by draft id. A deleted draft is left out.
  attribute :draft_texts, if: proc { |_run, params| params&.dig(:steps) } do |run|
    ids = Array(run.output["drafts"]).filter_map { |draft| draft["draft_id"] }
    ids.empty? ? {} : run.workspace.drafts.where(id: ids).pluck(:id, :content).to_h
  end
end
