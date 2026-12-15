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
        return create_newsletter_profile if @newsletter_key

        profile = directory.pick!(params.permit(:key, :profile, :name).to_h.symbolize_keys)
        render json: { data: profile_json(profile) }, status: :created
      rescue Mentions::Directory::Invalid => e
        render_error(e.message)
      end

      private

      PROFILE = %r{\Ahttps://www\.linkedin\.com/(?:in|company)/[a-zA-Z0-9_-]{1,150}/?\z}

      def create_newsletter_profile
        input = params.permit(:key, :profile, :name)
        name = input[:name].to_s.squish
        unless input[:key] == "linkedin" && PROFILE.match?(input[:profile].to_s) && name.length.between?(1, 120)
          return render_error("Expected a LinkedIn person or company link and name.")
        end

        target = Mentions::LinkedinTarget.new(current_workspace, current_user).resolve(input[:profile])
        kind = input[:profile].include?("/company/") ? "organization" : "person"
        unless target.kind == kind && target.urn.match?(/\Aurn:li:#{kind}:[A-Za-z0-9_-]+\z/)
          return render_error("Unexpected LinkedIn identity.")
        end
        if target.name.present? && !target.name.squish.casecmp?(name)
          return render_error("The tracked LinkedIn name differs.")
        end

        profile = current_workspace.mention_profiles.find_or_create_by!(source_key: "linkedin:#{target.urn}") do |entry|
          entry.assign_attributes(created_by: current_user, name: name, linkedin_name: name, linkedin_urn: target.urn,
                                   kind: kind, last_used_at: Time.current)
        end
        unless profile.kind == kind && profile.linkedin_urn == target.urn && profile.name.casecmp?(name) &&
               profile.linkedin_display_name.casecmp?(name)
          return render_error("The saved LinkedIn identity differs.")
        end

        render json: { data: profile_json(profile) }, status: :created
      rescue Mentions::LinkedinTarget::Unresolved => e
        render_error(e.message, code: "UNPROCESSABLE_ENTITY")
      end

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
