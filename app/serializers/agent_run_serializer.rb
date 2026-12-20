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

  # The image on each draft the run saved, as it is now, by draft id: the
  # asset, its address and its description. Drafts without one are left out.
  attribute :draft_images, if: proc { |_run, params| params&.dig(:steps) } do |run|
    ids = Array(run.output["drafts"]).filter_map { |draft| draft["draft_id"] }
    drafts = ids.empty? ? [] : run.workspace.drafts.where(id: ids).where.not(media_asset_id: nil).includes(media_asset: { file_attachment: :blob })
    drafts.to_h do |draft|
      [draft.id, { asset_id: draft.media_asset_id, url: PublicBlobUrl.for(draft.media_asset.file),
                   alt_text: draft.shared_media_items.first&.dig("alt_text") }]
    end
  end
end
