# frozen_string_literal: true

module BioPages
  # A post's links are checked once, when it publishes. A bio link stays up for
  # months and a site can turn bad after it was added, so every enabled
  # destination is checked again each day. A link Web Risk lists is turned off
  # (its short link answers 410 at once) and the workspace's admins are told.
  class SafetyRecheckJob < ApplicationJob
    queue_as :integrations

    BATCH = 200

    def perform
      return unless ShortLinks::WebRisk.configured?

      BioItem.links.enabled.where(disabled_reason: nil).includes(:bio_page).find_in_batches(batch_size: BATCH) do |items|
        unsafe = ShortLinks::WebRisk.unsafe(items.filter_map(&:url))
        next if unsafe.empty?

        items.select { |item| unsafe.include?(item.url) }.each { |item| turn_off(item) }
      end
    end

    private

    def turn_off(item)
      item.update_columns(enabled: false, disabled_reason: "web_risk", updated_at: Time.current)
      item.short_links.update_all(disabled_at: Time.current, disabled_reason: "web_risk", updated_at: Time.current)
      ShortLinkRedirectsController.forget_all
      PublicBioPagesController.forget_all
      NotificationService.new(workspace: item.workspace).notify_admins(
        title: "A link on your Link in bio page was turned off",
        body: "\"#{item.title.presence || item.url}\" points to a site that Google lists as unsafe, so Olli turned it off.",
        notification_type: "bio_link_disabled", link: "/link-in-bio",
        metadata: { bio_item_id: item.id, url: item.url }
      )
    rescue StandardError => e
      Rails.error.report(e, handled: true)
    end
  end
end
