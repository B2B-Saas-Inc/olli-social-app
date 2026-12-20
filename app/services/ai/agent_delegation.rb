# frozen_string_literal: true

module Ai
  # What the avatar's agent tools do (see AvatarAgentTools), for the person in
  # the chat: start the writer agents as them, report their own runs, and
  # propose context notes in their name for an admin to approve.
  class AgentDelegation
    def initialize(workspace:, user:)
      @workspace = workspace
      @user = user
    end

    def write_posts(args)
      return { success: false, error: "Only members of this workspace can start the writer agents." } unless
        AgentRunPolicy.new(@user, AgentRun.new(workspace: @workspace, user: @user)).create?

      brief = ::Agents::Brief.from(workspace: @workspace, user: @user,
                                   params: args.slice(:goal, :platforms, :sources, :angle, :campaign_id).merge(image: image(args)))
      refusal = brief.image && ::Agents::PostImages.refusal(@workspace, @user)
      return refusal if refusal

      unless args[:no_more_detail]
        question = ::Agents::BriefReadiness.new(brief).question
        return { success: true, status: "needs_detail", ask_user: question } if question
      end

      run = ::Agents::Orchestrator.queue(workspace: @workspace, user: @user, brief: brief)
      { success: true, status: "started", agent_run_id: run.id,
        message: "The writer agents are drafting #{brief.platforms.map { |p| network_name(p) }.to_sentence}" \
                 "#{", with an image made in Studio" if brief.image}. Progress shows in this chat; #{where_drafts_go}" }
    rescue ::Agents::Brief::Invalid => e
      { success: false, error: e.message }
    end

    def run_report(run_id)
      runs = @workspace.agent_runs.where(user: @user, agent: ::Agents::Orchestrator.agent_name)
      run = run_id.present? ? runs.find_by(id: run_id) : runs.order(created_at: :desc).first
      return { success: false, error: "No writer agents run of yours has that id." } unless run

      output = run.finished? ? run.output.to_h : {}
      { success: true, agent_run_id: run.id, status: run.status, error: run.error.presence,
        summary: output["summary"], drafts: run_drafts(output["drafts"]), image: output["image"],
        needs_detail: Array(output["needs_detail"]).map { |ask| ask.slice("platform", "question") } }.compact
    end

    def propose_note(args)
      run = @workspace.agent_runs.create!(
        user: @user, agent: "avatar", trigger: "user", status: "succeeded", input: args.to_h.stringify_keys,
        trace_id: SecureRandom.uuid, span_id: SecureRandom.uuid, started_at: Time.current, finished_at: Time.current
      )
      entry = ContextStore.add(workspace: @workspace, kind: args[:kind], body: args[:body], title: args[:title],
                               by: run, source_type: "agent", source_ref: run.id)
      if entry.agent_run_id != run.id
        return { success: true, status: "already_known",
                 message: "Olli already has a note that says this." }
      end

      { success: true, status: entry.status, note_id: entry.id,
        message: "Proposed. A workspace admin approves it under Settings, What Olli knows." }
    rescue ContextStore::Refused, ActiveRecord::RecordInvalid => e
      { success: false, error: e.message }
    end

    private

    # Where the workspace lets agents schedule, each draft waits in its
    # author's Approvals and approving it schedules it.
    def where_drafts_go
      if ::Agents::Autonomy.may_schedule?(@workspace)
        "each draft waits in its author's Approvals, and approving it schedules it. Nothing is posted before that."
      else
        "the drafts land in Drafts for the user to review and schedule."
      end
    end

    # The drafts the run saved, as they are now: a person may have edited them.
    def run_drafts(saved)
      ids = Array(saved).filter_map { |draft| draft["draft_id"] }
      @workspace.drafts.where(id: ids).map do |draft|
        { draft_id: draft.id, platform: draft.platform, content: draft.content, image_asset_id: draft.media_asset_id }.compact
      end
    end

    # The brief's image choice from the tool's two flat arguments.
    def image(args)
      mode = args[:image].to_s
      return nil if mode.blank? || mode == "none"

      { mode: mode, template_id: args[:image_template_id] }.compact
    end

    def network_name(platform)
      { "linkedin" => "LinkedIn", "twitter" => "X" }.fetch(platform.to_s, platform.to_s)
    end
  end
end
