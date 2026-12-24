# frozen_string_literal: true

# Campaigns that answer a keyword comment with a private message.
module Api
  module V1
    class CommentCampaignsController < BaseController
      require_module :comment_campaigns

      before_action :set_campaign, except: %i[index create posts]

      FIELDS = [:name, :social_account_id, :post_external_id, :post_title, :post_url, :match_mode, :wait_for_reply,
                :opening_message, :follow_message, :message, :public_reply, :link_url, { keywords: [], asks: [] }].freeze

      def index
        authorize CommentCampaign.new(workspace: current_workspace)
        campaigns = policy_scope(current_workspace.comment_campaigns).includes(social_account: :integration).order(created_at: :desc)
        render json: CommentCampaignSerializer.new(campaigns.to_a).serializable_hash
      end

      def show
        authorize @campaign
        render_resource(@campaign, CommentCampaignSerializer)
      end

      # New campaigns start off.
      def create
        campaign = current_workspace.comment_campaigns.build(created_by: current_user)
        authorize campaign
        save(campaign, status: :created)
      end

      def update
        authorize @campaign
        save(@campaign)
      end

      def destroy
        authorize @campaign
        @campaign.destroy!
        head :no_content
      end

      def enable
        authorize @campaign
        problems = @campaign.problems
        return render_error(problems.first, code: "campaign_not_ready", details: problems) if problems.any?

        ::CommentCampaigns::Client.new(@campaign.social_account).subscribe!
        @campaign.update!(enabled: true, enabled_at: Time.current) unless @campaign.enabled?
        render_resource(@campaign, CommentCampaignSerializer)
      rescue Faraday::Error, JSON::ParserError, KeyError, ::Social::PublishError => e
        render_error("Could not turn on comment notifications. #{::Social::ErrorMessage.from(e)}", code: "meta_refused")
      end

      def disable
        authorize @campaign
        @campaign.update!(enabled: false)
        render_resource(@campaign, CommentCampaignSerializer)
      end

      def contacts
        authorize @campaign
        render_paginated(@campaign.contacts.newest_first, CommentCampaignContactSerializer)
      end

      # The account's recent posts, for the post picker.
      def posts
        authorize CommentCampaign.new(workspace: current_workspace)
        account = accounts.find(params[:social_account_id])
        render json: { data: ::CommentCampaigns::Client.new(account).posts }
      rescue Faraday::Error, JSON::ParserError, KeyError, ::Social::PublishError => e
        render_error("Could not read the account's posts. #{::Social::ErrorMessage.from(e)}", code: "meta_refused")
      end

      private

      def set_campaign
        @campaign = current_workspace.comment_campaigns.find(params[:id])
      end

      # The accounts this admin may post as.
      def accounts
        ::SocialAccount.destinations_for(current_user, current_workspace).where(platform: CommentCampaign::PLATFORMS)
      end

      def save(campaign, status: :ok)
        campaign.assign_attributes(params.require(:comment_campaign).permit(*FIELDS))
        accounts.find(campaign.social_account_id) if campaign.social_account_id_changed? && campaign.social_account_id
        # Another account needs its own notifications, which turning on sets up.
        campaign.enabled = false if campaign.persisted? && (campaign.social_account_id_changed? || campaign.problems.any?)
        unless campaign.save
          return render_error(campaign.errors.full_messages.first, code: "invalid_campaign", details: campaign.errors.full_messages)
        end

        render_resource(campaign, CommentCampaignSerializer, status: status)
      end
    end
  end
end
