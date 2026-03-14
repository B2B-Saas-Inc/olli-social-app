# frozen_string_literal: true

module Api
  module V1
    class TrackedProfilesController < BaseController
      before_action :set_tracked_profile, only: [:show, :update, :destroy]
      before_action :authorize_admin!, only: [:create, :update, :destroy]

      def index
        profiles = current_workspace.tracked_profiles
          .active_profiles
          .includes(:campaign, :user)
          .order(created_at: :desc)

        profiles = profiles.where(profile_type: params[:type]) if params[:type].present?
        profiles = profiles.where(campaign_id: params[:campaign_id]) if params[:campaign_id].present?

        render json: {
          data: profiles.map { |p| serialize_profile(p) },
          meta: { total: profiles.size }
        }
      end

      def show
        render json: { data: serialize_profile(@tracked_profile) }
      end

      def create
        profile = current_workspace.tracked_profiles.build(tracked_profile_params)
        profile.added_by = current_user

        if profile.save
          # Send invite email if email provided
          TrackedProfileMailer.invite(profile).deliver_later if profile.metadata["email"].present?
          render json: { data: serialize_profile(profile) }, status: :created
        else
          render json: { errors: profile.errors.full_messages }, status: :unprocessable_entity
        end
      end

      def update
        if @tracked_profile.update(tracked_profile_params)
          render json: { data: serialize_profile(@tracked_profile) }
        else
          render json: { errors: @tracked_profile.errors.full_messages }, status: :unprocessable_entity
        end
      end

      def destroy
        @tracked_profile.update!(active: false)
        render json: { data: nil }
      end

      private

      def set_tracked_profile
        @tracked_profile = current_workspace.tracked_profiles.find(params[:id])
      end

      def tracked_profile_params
        params.require(:tracked_profile).permit(
          :profile_type, :linkedin_urn, :linkedin_username, :display_name,
          :headline, :photo_url, :profile_url, :campaign_id,
          :compensation_model, :compensation_rate,
          metadata: {}
        )
      end

      def authorize_admin!
        policy = WorkspacePolicy.new(current_user, current_workspace)
        render json: { error: "Forbidden" }, status: :forbidden unless policy.manage?
      end

      def serialize_profile(profile)
        {
          id: profile.id,
          profile_type: profile.profile_type,
          display_name: profile.display_name,
          headline: profile.headline,
          photo_url: profile.photo_url,
          profile_url: profile.profile_url,
          linkedin_urn: profile.linkedin_urn,
          linkedin_username: profile.linkedin_username,
          invite_status: profile.invite_status,
          compensation_model: profile.compensation_model,
          compensation_rate: profile.compensation_rate,
          estimated_compensation: profile.compute_compensation,
          cached_metrics: profile.cached_metrics,
          campaign_id: profile.campaign_id,
          last_synced_at: profile.last_synced_at,
          created_at: profile.created_at
        }
      end
    end
  end
end
