# frozen_string_literal: true

module PostImports
  # Adds the posts made outside Olli on a workspace's connected accounts to its
  # calendar as published posts, so PostMetrics::Sync reads their numbers too.
  # LinkedIn has its own import (Linkedin::SyncService). X bills every read, so
  # it is not imported.
  #
  # A post is known by its network's id within the workspace. A post Olli
  # published is never touched; one imported before is brought up to date.
  # Imported posts are marked with imported_at and saved without the publisher,
  # so nothing is sent and no publish follow-up (points, goals, PostHog, Feed,
  # Slack) runs for them.
  class Run
    IMPORTERS = {
      "instagram" => Importers::Instagram,
      "facebook" => Importers::Facebook,
      "threads" => Importers::Threads,
      "bluesky" => Importers::Bluesky,
      "youtube" => Importers::Youtube
    }.freeze
    LOOKBACK = PostMetrics::Sync::LOOKBACK
    # A post this new may be one Olli is still recording as published; it waits
    # for the next run rather than being imported a second time.
    SETTLE = 30.minutes
    NAMES = { "instagram" => "Instagram", "facebook" => "Facebook", "threads" => "Threads",
              "bluesky" => "Bluesky", "youtube" => "YouTube" }.freeze

    Result = Data.define(:imported, :updated, :failed)

    def initialize(workspace, platforms: IMPORTERS.keys)
      @workspace = workspace
      @platforms = platforms & IMPORTERS.keys
    end

    def call
      @imported = @updated = @failed = 0

      accounts.each do |account|
        importer = IMPORTERS.fetch(account.platform).new(account)
        unless importer.available?
          log(:info, account, "skipped (#{importer.unavailable_reason})")
          next
        end

        before = [@imported, @updated]
        store(account, importer.posts(since: LOOKBACK.ago))
        log(:info, account, "imported #{@imported - before[0]}, updated #{@updated - before[1]}")
      rescue StandardError => e
        @failed += 1
        report(account, e)
      end

      Result.new(imported: @imported, updated: @updated, failed: @failed)
    end

    private

    # Accounts a post can be addressed to: personal ones and the workspace's
    # chosen company page on each network. A connection brings every page its
    # owner manages, often other brands', so the rest are left out.
    def accounts
      pages = Social::CompanyPages.new(@workspace)
      @workspace.social_accounts.status_active.where(platform: @platforms)
                .joins(:integration).merge(Integration.status_active)
                .includes(:integration, :user)
                .select { |account| pages.destination?(account) && account.connected? }
    end

    def store(account, posts)
      posts = posts.select { |post| post.published_at <= SETTLE.ago }
      known = @workspace.calendar_events.where(platform: account.platform, external_post_id: posts.flat_map(&:ids))
                        .index_by(&:external_post_id)

      posts.each do |post|
        event = post.ids.filter_map { |id| known[id] }.first
        if event.nil?
          create(account, post)
        elsif event.imported?
          update(event, post)
        end
      rescue ActiveRecord::RecordNotUnique
        # Another run imported it meanwhile.
        next
      rescue ActiveRecord::RecordInvalid => e
        log(:warn, account, "could not import #{post.id}: #{e.record.errors.full_messages.to_sentence}")
      end
    end

    def create(account, post)
      @workspace.calendar_events.create!(
        social_account: account, user: account.user, status: :published, imported_at: Time.current,
        external_post_id: post.id, **details(account.platform, post)
      )
      @imported += 1
    end

    # The post may have been edited on the network since it was last read.
    def update(event, post)
      event.assign_attributes(details(event.platform, post))
      return unless event.changed?

      event.save!
      @updated += 1
    end

    def details(platform, post)
      { external_post_url: post.url.presence, content: post.text.to_s, title: title(platform, post),
        scheduled_for: post.published_at, published_at: post.published_at }
    end

    def title(platform, post)
      text = (post.title.presence || post.text).to_s.squish
      text.present? ? text.truncate(200, separator: " ") : "#{NAMES.fetch(platform, platform.to_s.titleize)} post"
    end

    # A network refusing a request (expired token, missing permission) is the
    # network's answer, not a bug: it is logged, not reported.
    def report(account, error)
      log(:warn, account, "failed: #{Social::ErrorMessage.from(error)}")
      return if error.is_a?(Faraday::ClientError) || error.is_a?(Social::PublishError)

      Rails.error.report(error, handled: true, context: { feature: "post_import", platform: account.platform,
                                                          workspace_id: @workspace.id, social_account_id: account.id })
    end

    def log(level, account, message)
      Rails.logger.public_send(level, "[PostImports] #{account.platform} account #{account.id}: #{message}")
    end
  end
end
