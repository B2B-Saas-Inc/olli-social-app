# frozen_string_literal: true

module Api
  module V1
    # The agents' shared notes about a workspace and its people (see
    # ContextStore). Only where the ai-agents flag is on.
    class ContextEntriesController < BaseController
      require_module "ai-agents"
      before_action :set_entry, only: %i[update destroy approve reject history]

      rescue_from ::ContextStore::Refused do |error|
        render_error(error.message, code: "context_refused")
      end

      # GET /v1/workspaces/:workspace_id/context_entries?status=proposed&kind=voice
      def index
        authorize ContextEntry.new(workspace: current_workspace), :index?
        entries = policy_scope(current_workspace.context_entries).includes(:author)
        entries = params[:status] == "proposed" ? entries.proposed : entries.where(status: "active")
        entries = entries.where(kind: params[:kind]) if params[:kind].in?(ContextEntry::KINDS)
        render_paginated(entries.order(:kind, created_at: :desc), ContextEntrySerializer,
                         meta: { proposed_count: current_workspace.context_entries.proposed.count })
      end

      # POST /v1/workspaces/:workspace_id/context_entries
      def create
        author = author_param
        authorize ContextEntry.new(workspace: current_workspace, author: author), :create?
        entry = ContextStore.add(workspace: current_workspace, kind: entry_params[:kind], title: entry_params[:title],
                                 body: entry_params[:body], author: author, source_type: "user",
                                 source_ref: voice_card_ref(author), by: current_user)
        render_resource(entry, ContextEntrySerializer, status: :created)
      rescue ActiveRecord::RecordInvalid => e
        render_error("Validation failed", details: e.record.errors.full_messages)
      end

      # PATCH /v1/workspaces/:workspace_id/context_entries/:id — a new version
      # that replaces this one.
      def update
        authorize @entry
        revised = ContextStore.revise(@entry, title: entry_params.fetch(:title, @entry.title),
                                              body: entry_params[:body], by: current_user)
        render_resource(revised, ContextEntrySerializer)
      rescue ActiveRecord::RecordInvalid => e
        render_error("Validation failed", details: e.record.errors.full_messages)
      end

      # DELETE — retires the entry; its history stays.
      def destroy
        authorize @entry
        raise ContextStore::Refused, "Change this in Company settings." if @entry.from_setting?

        ContextStore.retire(@entry, by: current_user, reason: "removed by #{current_user.full_name}")
        head :no_content
      end

      def approve
        authorize @entry
        render_resource(ContextStore.approve(@entry, by: current_user), ContextEntrySerializer)
      end

      def reject
        authorize @entry
        render_resource(ContextStore.reject(@entry, by: current_user, note: params[:note]), ContextEntrySerializer)
      end

      # GET .../:id/history — this entry, the versions it replaced, and what
      # happened to each.
      def history
        authorize @entry
        chain = [@entry]
        chain << chain.last.supersedes while chain.last.supersedes && chain.size < 20
        events = ContextEntryEvent.where(context_entry_id: chain.map(&:id)).order(:created_at)
        render json: {
          data: {
            versions: ContextEntrySerializer.new(chain).serializable_hash[:data],
            events: events.map do |event|
              event.slice(:id, :context_entry_id, :action, :actor_type, :actor_id, :note, :created_at)
            end
          }
        }
      end

      # POST .../refresh_voice — asks the context steward to rewrite the
      # caller's voice card from their posts.
      def refresh_voice
        authorize ContextEntry.new(workspace: current_workspace, author: current_user), :refresh_voice?
        problem = Agents::Control.reason(Agents::ContextSteward.agent_name, current_workspace)
        return render_error(problem, code: "agents_unavailable") if problem

        Agents::ContextStewardJob.perform_later(current_workspace.id, [current_user.id], current_user.id)
        render json: { data: { queued: true } }, status: :accepted
      end

      # POST .../refresh_insights — asks the analytics agent to update the
      # workspace's insights from its post numbers.
      def refresh_insights
        authorize ContextEntry.new(workspace: current_workspace), :refresh_insights?
        problem = Agents::Control.reason(Agents::Analytics.agent_name, current_workspace)
        return render_error(problem, code: "agents_unavailable") if problem
        unless Agents::Analytics.enough_data?(current_workspace)
          return render_error("Olli needs #{PostMetrics::Performance::MIN_POSTS} posts with numbers on one network " \
                              "in the last 90 days first.", code: "not_enough_posts")
        end

        Agents::AnalyticsJob.perform_later(current_workspace.id, current_user.id)
        render json: { data: { queued: true } }, status: :accepted
      end

      private

      def set_entry
        @entry = current_workspace.context_entries.includes(:author).find(params[:id])
      end

      def entry_params
        params.require(:context_entry).permit(:kind, :title, :body, :author_id)
      end

      # A voice note about a person is their voice card, which replaces the
      # steward's and which it then leaves alone.
      def voice_card_ref(author)
        "voice_card" if author && entry_params[:kind] == "voice"
      end

      # Only a member of this workspace can be an entry's author.
      def author_param
        id = entry_params[:author_id]
        return nil if id.blank?

        User.where(id: WorkspaceMembership.active_members.where(workspace_id: current_workspace.id).select(:user_id))
            .find(id)
      end
    end
  end
end
