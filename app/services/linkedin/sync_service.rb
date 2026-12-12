# frozen_string_literal: true

module Linkedin
  class SyncService
    # How much later than its LinkedIn time a post must have been saved to count
    # as imported rather than written in Olli.
    IMPORT_LAG = 1.minute
    # How much of the chosen page's history is read to claim earlier imports.
    HISTORY_PAGES = 10
    HISTORY_PAGE_SIZE = 100

    def initialize(integration)
      @integration = integration
      @workspace = integration.workspace
      @post_failures = []
    end

    def sync!
      Rails.logger.info("[LinkedinSync] Starting sync for integration #{@integration.id}")

      sync_user_posts
      sync_organization_posts
      prune_other_pages
      report_post_failures
      update_last_sync

      Rails.logger.info("[LinkedinSync] Completed sync for integration #{@integration.id}")
    end

    private

    def sync_user_posts
      post_service = PostService.new(@integration)
      posts = post_service.fetch_user_posts(count: 50)

      Rails.logger.info("[LinkedinSync] Fetched #{posts.size} user posts")

      posts.each do |post|
        sync_post_to_calendar(post, author_type: "user")
      end
    rescue StandardError => e
      Rails.logger.error("[LinkedinSync] Error syncing user posts: #{e.class}: #{e.message}")
      Rails.logger.error(e.backtrace&.first(5)&.join("\n"))
      report_error(e, sync_stage: "profile")
    end

    def sync_organization_posts
      # Only sync the org explicitly associated with this workspace.
      # The user may be admin of many LinkedIn pages — importing all of them
      # would bleed unrelated company posts into this workspace's calendar.
      selected_org_id = @integration.platform_settings&.dig("selected_organization_id")
      return unless selected_org_id.present?

      org = {
        id: selected_org_id,
        name: @integration.platform_settings&.dig("selected_organization_name")
      }

      post_service = PostService.new(@integration)
      posts = post_service.fetch_organization_posts(organization_id: org[:id], count: 50)
      Rails.logger.info("[LinkedinSync] Fetched #{posts.size} posts for org #{org[:id]} (#{org[:name]})")

      page = page_account(selected_org_id)
      posts.each do |post|
        sync_post_to_calendar(post, author_type: "organization", page: page)
      end
      claim_earlier_imports(post_service, selected_org_id, page)
    rescue StandardError => e
      Rails.logger.error("[LinkedinSync] Error syncing org #{selected_org_id} posts: #{e.class}: #{e.message}")
      Rails.logger.error(e.backtrace&.first(5)&.join("\n"))
      report_error(e, sync_stage: "organization", organization_id: selected_org_id)
    end

    # page: the company page's social account, for a post made on that page.
    def sync_post_to_calendar(post, author_type:, page: nil)
      return unless post[:id].present?

      event = @workspace.calendar_events.find_or_initialize_by(
        platform: "linkedin",
        linkedin_post_id: post[:id]
      )
      # A post published through Olli keeps what Olli wrote and who wrote it.
      return if event.persisted? && event.external_post_id.present?

      text = Commentary.plain(post[:text])
      posted_at = post[:created_at] || Time.current
      published = post[:lifecycle_state] == "PUBLISHED"
      event.assign_attributes(
        user: @integration.user,
        integration: @integration,
        title: truncate_title(text),
        content: text,
        author_type: author_type == "organization" ? "organization" : "personal",
        scheduled_for: posted_at,
        status: published ? :published : :scheduled
      )
      mark_page_import(event, page, posted_at) if page && published

      event.save!
    rescue StandardError => e
      Rails.logger.error("[LinkedinSync] Error syncing post #{post[:id]}: #{e.message}")
      @post_failures << [post[:id], e]
    end

    # The page a post came from, so that it can be removed if the workspace
    # chooses another page. Only posts already live on LinkedIn: Olli publishes
    # a scheduled post that has an account.
    def mark_page_import(event, page, posted_at)
      return unless event.new_record? || event.imported? || made_on_linkedin?(event, posted_at)

      event.social_account = page
      event.imported_at ||= Time.current
    end

    # Posts this sync added before it recorded imports were saved after they
    # went live. A post written in Olli before social accounts was saved first.
    def made_on_linkedin?(event, posted_at)
      event.created_at > posted_at + IMPORT_LAG
    end

    def page_account(organization_id)
      @workspace.social_accounts.find_by(platform: "linkedin", account_type: "organization",
                                         external_id: organization_id.to_s, integration_id: @integration.id)
    end

    # Posts imported before imports were marked carry no page. Those in the
    # chosen page's history are claimed for it; the rest came from another page.
    def claim_earlier_imports(post_service, organization_id, page)
      return unless page && unclaimed_imports.exists?

      ids = page_history(post_service, organization_id)
      unclaimed_imports.where(linkedin_post_id: ids).find_each do |event|
        event.update!(social_account: page, imported_at: Time.current)
      end
      @history_read = true
    end

    def page_history(post_service, organization_id)
      ids = []
      HISTORY_PAGES.times do |index|
        posts = post_service.fetch_organization_posts(organization_id: organization_id, count: HISTORY_PAGE_SIZE,
                                                      start: index * HISTORY_PAGE_SIZE)
        ids.concat(posts.pluck(:id))
        break if posts.size < HISTORY_PAGE_SIZE
      end
      ids
    end

    # Company page posts imported from a page the workspace no longer uses.
    # Posts published through Olli are never touched.
    def prune_other_pages
      chosen = @integration.platform_settings&.dig("selected_organization_id").presence&.to_s
      stale = page_imports.where.not(social_account_id: nil)
      stale = stale.where.not(social_account_id: page_ids(chosen)) if chosen
      # Unclaimed posts go only once the chosen page's history has been read.
      stale = stale.or(unclaimed_imports) if chosen.nil? || @history_read
      count = stale.count
      return if count.zero?

      stale.find_each(&:destroy!)
      Rails.logger.info("[LinkedinSync] Removed #{count} posts imported from a page this workspace no longer uses")
    rescue StandardError => e
      Rails.logger.error("[LinkedinSync] Error removing other pages' posts: #{e.class}: #{e.message}")
      report_error(e, sync_stage: "prune")
    end

    def page_ids(organization_id)
      @workspace.social_accounts.where(platform: "linkedin", account_type: "organization", external_id: organization_id)
                .select(:id)
    end

    def page_imports
      @workspace.calendar_events.where(platform: "linkedin", author_type: "organization", external_post_id: [nil, ""])
                .where.not(linkedin_post_id: [nil, ""])
                .where.not(imported_at: nil)
    end

    # Imported company page posts from before imports were marked.
    def unclaimed_imports
      @workspace.calendar_events.where(platform: "linkedin", author_type: "organization", external_post_id: [nil, ""],
                                       imported_at: nil, social_account_id: nil, status: :published)
                .where.not(linkedin_post_id: [nil, ""])
                .where("calendar_events.created_at > calendar_events.scheduled_for + ?::interval", "#{IMPORT_LAG.to_i} seconds")
    end

    # One report per error class: a single cause can fail every post in a run.
    # Each post is still logged above.
    def report_post_failures
      @post_failures.group_by { |_, error| error.class }.each_value do |failures|
        report_error(
          failures.first.last,
          sync_stage: "post",
          failed_posts: failures.size,
          post_ids: failures.first(5).map(&:first)
        )
      end
    end

    def report_error(error, **context)
      Rails.error.report(error, handled: true, context: {
                           user_id: @integration.user_id,
                           feature: "linkedin_sync",
                           workspace_id: @workspace.id,
                           integration_id: @integration.id,
                           **context
                         })
    end

    def update_last_sync
      @integration.update!(last_sync_at: Time.current)
    end

    def truncate_title(text)
      return "LinkedIn Post" if text.blank?

      text.truncate(200, separator: " ")
    end
  end
end
