# frozen_string_literal: true

module Api
  module V1
    # Publishes or schedules one piece of content to several accounts at once.
    class SocialPostsController < BaseController
      # POST /api/v1/workspaces/:workspace_id/social_posts
      def create
        authorize CalendarEvent.new(workspace: current_workspace), :create?, policy_class: CalendarEventPolicy

        media_asset = params[:media_asset_id].presence && current_workspace.assets.find(params[:media_asset_id])
        events = ::Social::Composer.new(workspace: current_workspace, user: current_user).call(
          account_ids: params[:social_account_ids],
          content: params[:content],
          scheduled_for: params[:scheduled_for].presence,
          media_asset: media_asset,
          campaign: params[:campaign_id].presence && current_workspace.campaigns.find(params[:campaign_id]),
          versions: fitted(versions, media_asset), engagements: engagement_params, slack_amplification: slack_params,
          link_settings: link_settings_param
        )
        track(events)

        render json: { data: CalendarEventSerializer.new(events).serializable_hash[:data] }, status: :created
      rescue ::Social::Composer::Invalid => e
        render_error(e.message, code: "invalid_post", details: e.details)
      end

      private

      # fit_media_sizes: true sends each network the size of the video that fits
      # it best, as Compose does in the browser. A network whose version names
      # its own file keeps it. Off by default: Compose sends the exact sizes.
      def fitted(versions, media_asset)
        return versions unless media_asset && ActiveModel::Type::Boolean.new.cast(params[:fit_media_sizes])

        platforms = current_workspace.social_accounts.where(id: Array(params[:social_account_ids])).distinct.pluck(:platform)
        platforms.each_with_object(versions.dup) do |platform, all|
          next if all[platform]&.key?(:media_asset)

          all[platform] = (all[platform] || {}).merge(media_asset: ::Assets::SizeChoice.pick(platform, media_asset))
        end
      end

      def link_settings_param
        given = params[:link_settings]
        given.permit(*::ShortLinks::Plan::PERMITTED).to_h if given.is_a?(ActionController::Parameters)
      end

      def slack_params
        options = params[:slack_amplification]
        return if options.nil?
        raise ::Social::Composer::Invalid, ["Provide a Slack channel and message"] unless options.is_a?(ActionController::Parameters)

        options.permit(:team_id, :channel_id, :message)
      end

      def engagement_params
        items = params.fetch(:engagements, [])
        unless items.is_a?(Array) && items.size <= 64 && items.all?(ActionController::Parameters)
          raise ::Social::Composer::Invalid, ["Provide a list of up to 64 engagements"]
        end

        items.map { |item| item.permit(:target_id, :actor_id, :kind, :body, :delay_minutes).to_h }
      end

      # What differs for one network, from versions[<platform>]. A key that is
      # sent replaces the shared value, even with nothing.
      def versions
        given = params[:versions]
        return {} unless given.is_a?(ActionController::Parameters)

        SocialAccount::PLATFORMS.each_with_object({}) do |platform, all|
          next unless given[platform].is_a?(ActionController::Parameters)

          fields = %i[content media_asset_id]
          fields << :alt_text if %w[threads bluesky].include?(platform)
          fields += %i[title visibility made_for_kids thumbnail_asset_id] if platform == "youtube"
          if (given[platform].keys - fields.map(&:to_s) - ["replies"]).any?
            raise ::Social::Composer::Invalid,
                  ["Unsupported #{platform} version field"]
          end

          all[platform] = version(given[platform].permit(*fields, replies: []))
        end
      end

      def version(sent)
        version = sent.slice(:title, :visibility, :made_for_kids, :thumbnail_asset_id).to_h.symbolize_keys
        version[:alt_text] = sent[:alt_text] if sent.key?(:alt_text)
        version[:content] = sent[:content].to_s if sent.key?(:content)
        version[:replies] = Array(sent[:replies]) if sent.key?(:replies)
        version[:media_asset] = sent[:media_asset_id].presence && current_workspace.assets.find(sent[:media_asset_id]) if sent.key?(:media_asset_id)
        version
      end

      def track(events)
        events.each do |event|
          PosthogService.capture(
            distinct_id: current_user.id,
            event: "content_scheduled",
            properties: { workspace_id: current_workspace.id, platform: event.platform,
                          scheduled_for: event.scheduled_for&.iso8601, is_recurring: false }
          )
        end
      end
    end
  end
end
