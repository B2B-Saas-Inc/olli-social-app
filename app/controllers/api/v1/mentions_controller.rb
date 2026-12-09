# frozen_string_literal: true

module Api
  module V1
    # The people and companies Compose can tag, and the ones a post already
    # names. A post's text holds "@[Name](mention:<id>)" tokens for them.
    class MentionsController < BaseController
      MAX_IDS = 100

      before_action :authorize_mentions

      # GET /v1/workspaces/:workspace_id/mentions?ids=a,b
      # The saved profiles a post's tokens name.
      def index
        ids = params[:ids].to_s.split(",").map(&:strip).grep(/\A[0-9a-f-]{36}\z/i).first(MAX_IDS)
        profiles = policy_scope(current_workspace.mention_profiles).where(id: ids)
        render json: { data: profiles.map { |profile| profile_json(profile) } }
      end

      # GET /v1/workspaces/:workspace_id/mentions/suggestions?q=
      def suggestions
        render json: { data: directory.suggestions(params[:q]) }
      end

      # GET /v1/workspaces/:workspace_id/mentions/bluesky?q=
      def bluesky
        render json: { data: directory.bluesky(params[:q]) }
      end

      # POST /v1/workspaces/:workspace_id/mentions
      # { key } for a suggestion, or { key: "linkedin", profile, name } for a
      # LinkedIn person or company pasted as a link or URN.
      def create
        profile = directory.pick!(params.permit(:key, :profile, :name).to_h.symbolize_keys)
        render json: { data: profile_json(profile) }, status: :created
      rescue Mentions::Directory::Invalid => e
        render_error(e.message)
      end

      private

      def authorize_mentions
        authorize MentionProfile.new(workspace: current_workspace), action_name == "create" ? :create? : :index?
      end

      def directory
        Mentions::Directory.new(current_workspace, current_user)
      end

      def profile_json(profile)
        { id: profile.id, key: profile.source_key, name: profile.name, kind: profile.kind, avatar_url: profile.avatar_url,
          identities: profile.identities.compact }
      end
    end
  end
end
