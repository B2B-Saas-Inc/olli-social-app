# frozen_string_literal: true

module Api
  module V1
    module Admin
      # Offline evals of the writer prompts (see Agents::OfflineEval) and which
      # version of each prompt the writers get (Agents::PromptGate).
      class PromptEvalsController < BaseController
        # GET /api/v1/admin/prompt_evals
        def index
          evals = PromptEval.includes(:started_by, :accepted_by).order(created_at: :desc).limit(50)
          render json: { data: evals.map { |record| serialize(record) }, prompts: prompts }
        end

        # GET /api/v1/admin/prompt_evals/:id — with every replayed brief.
        def show
          record = PromptEval.find(params[:id])
          render json: { data: serialize(record).merge(cases: record.cases) }
        end

        # POST /api/v1/admin/prompt_evals { prompt_name, version } — the
        # released version when no version is given.
        def create
          version = params[:version].presence&.to_i
          record = Agents::OfflineEval.start(prompt_name: params.require(:prompt_name), version: version,
                                             by: current_user)
          audit("start_prompt_eval", record)
          render json: { data: serialize(record) }, status: :created
        rescue Agents::OfflineEval::Error => e
          render_error(e.message, status: :unprocessable_content)
        end

        # POST /api/v1/admin/prompt_evals/:id/accept — lets a failed version
        # through.
        def accept
          record = PromptEval.find(params[:id])
          record.accept!(by: current_user)
          audit("accept_prompt_eval", record)
          render json: { data: serialize(record) }
        rescue ArgumentError => e
          render_error(e.message, status: :unprocessable_content)
        end

        private

        def prompts
          Agents::PromptGate.prompt_names.map do |name|
            released = PosthogPromptsService.released(name)&.fetch("version", nil)
            { name: name, released_version: released, served_version: Agents::OfflineEval.served_version(name) }
          end
        end

        def serialize(record)
          {
            id: record.id, prompt_name: record.prompt_name, version: record.version,
            baseline_version: record.baseline_version, status: record.status, summary: record.summary,
            cases_count: record.cases.size, cost_usd: record.cost_usd.to_f, error: record.error,
            started_by: record.started_by&.full_name, accepted_by: record.accepted_by&.full_name,
            accepted_at: record.accepted_at, finished_at: record.finished_at, created_at: record.created_at
          }
        end

        def audit(action, record)
          AdminAuditLog.create!(admin: current_user, action: action, resource_type: "PromptEval",
                                resource_id: record.id, metadata: { prompt_name: record.prompt_name,
                                                                    version: record.version })
        end
      end
    end
  end
end
