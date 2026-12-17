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
        platform: child.input["platform"], author_id: child.input["author_id"], cost_usd: child.cost_usd&.to_f }
    end
  end
end
