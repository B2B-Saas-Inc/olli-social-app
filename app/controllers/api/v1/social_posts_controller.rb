# frozen_string_literal: true

module Api
  module V1
    # Publishes or schedules one piece of content to several accounts at once.
    # draft_ids: the drafts Compose staged into the post (agent drafts, one per
    # network); each one waiting for approval is approved by going out.
    class SocialPostsController < BaseController
      MAX_DRAFT_IDS = 10

      # POST /api/v1/workspaces/:workspace_id/social_posts
      def create
        authorize CalendarEvent.new(workspace: current_workspace), :create?, policy_class: CalendarEventPolicy

        media_asset = params[:media_asset_id].presence && current_workspace.assets.find(params[:media_asset_id])
        media_items = media_items_param(params[:media_items])
        composer = ::Social::Composer.new(workspace: current_workspace, user: current_user)
        requested = params[:scheduled_for].presence
        events = slot_booking(requested) do
          composer.call(
            account_ids: params[:social_account_ids],
            content: params[:content],
            scheduled_for: scheduled_time(requested, params[:social_account_ids]),
            media_asset: media_asset, media_items: media_items,
            campaign: params[:campaign_id].presence && current_workspace.campaigns.find(params[:campaign_id]),
            versions: fitted(versions, media_asset, media_items), engagements: engagement_params, slack_amplification: slack_params,
            link_settings: link_settings_param
          )
        end
        track(events)
        approve_drafts(requested && events.first&.scheduled_for)

        render json: { data: CalendarEventSerializer.new(events).serializable_hash[:data], meta: { warnings: composer.warnings } },
               status: :created
      rescue ::Social::Composer::Invalid => e
        render_error(e.message, code: "invalid_post", details: e.details)
      end

      private

      # fit_media_sizes: true sends each network the size of the video that fits
      # it best, as Compose does in the browser. A network whose version names
      # its own file keeps it. Off by default: Compose sends the exact sizes.
      # Several files are fitted one by one.
      def fitted(versions, media_asset, media_items = nil)
        return versions unless (media_asset || media_items.present?) && fit_sizes?

        platforms = current_workspace.social_accounts.where(id: Array(params[:social_account_ids])).distinct.pluck(:platform)
        platforms.each_with_object(versions.dup) do |platform, all|
          next if all[platform]&.key?(:media_asset) || all[platform]&.key?(:media_items)

          fitted = if media_items.present?
                     { media_items: fitted_items(media_items, platform) }
                   else
                     { media_asset: ::Assets::SizeChoice.pick(platform, media_asset) }
                   end
          all[platform] = (all[platform] || {}).merge(fitted)
        end
      end

      def fit_sizes?
        ActiveModel::Type::Boolean.new.cast(params[:fit_media_sizes])
      end

      # The items with each file swapped for its best size for this network. With
      # no network, or fitting off, they are as sent.
      def fitted_items(items, platform)
        return items unless platform && fit_sizes?

        assets = current_workspace.assets.where(id: ::Social::MediaList.asset_ids(items)).index_by(&:id)
        items.map do |item|
          asset = assets[item["asset_id"]]
          asset ? item.merge("asset_id" => ::Assets::SizeChoice.pick(platform, asset).id) : item
        end
      end

      # media_items: [{ asset_id:, alt_text: }], in order. nil when not sent.
      def media_items_param(given)
        ::Social::MediaList.normalize(::Social::MediaList.from_params(given))
      rescue ArgumentError => e
        raise ::Social::Composer::Invalid, [e.message]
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
          fields << :alt_text if ::Social::MediaRules::ALT_TEXT_PLATFORMS.include?(platform)
          fields += %i[title visibility made_for_kids thumbnail_asset_id] if platform == "youtube"
          if (given[platform].keys - fields.map(&:to_s) - %w[replies media_items]).any?
            raise ::Social::Composer::Invalid,
                  ["Unsupported #{platform} version field"]
          end

          all[platform] = version(given[platform].permit(*fields, replies: []))
          all[platform][:media_items] = media_items_param(given[platform][:media_items]) if given[platform].key?(:media_items)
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

      # Only drafts this person may schedule: a waiting agent draft, only its author.
      def approve_drafts(scheduled_for)
        ids = Array(params[:draft_ids]).compact_blank.first(MAX_DRAFT_IDS)
        return if ids.empty?

        current_workspace.drafts.where(id: ids).find_each do |draft|
          next unless policy(draft).schedule?

          ::Agents::Approval.mark_scheduled(draft, user: current_user, scheduled_for: scheduled_for)
        end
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
