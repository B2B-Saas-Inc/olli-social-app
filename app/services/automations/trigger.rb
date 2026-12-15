# frozen_string_literal: true

module Automations
  # Starts runs (spec 7.3, 7.4): one per new RSS item per automation, one per
  # signed webhook (a repeat within 24 hours returns the first run), and test
  # runs on the newest item or a sample body. Each run does its steps in a job.
  class Trigger
    # A new RSS item starts every enabled automation on its feed that was made
    # before the item appeared. Automations do not backfill.
    def self.rss_item!(item)
      automations = Automation.enabled.where(trigger_type: "rss_item", rss_feed_id: item.rss_feed_id)
      automations.filter_map do |automation|
        next if (item.published_at || item.created_at) <= automation.created_at

        new(automation).start(rss_feed_item: item)
      end
    end

    def initialize(automation)
      @automation = automation
    end

    # Returns [run, created]. created is false when the body repeats an earlier
    # one within 24 hours.
    def webhook!(payload, idempotency_key: nil)
      kept = Source.strip_secrets(payload)
      key = (idempotency_key.presence || Source.from_payload(@automation, payload).url).to_s.slice(0, 255).presence
      if key && (earlier = @automation.runs.real.where(idempotency_key: key, created_at: AutomationRun::IDEMPOTENCY_WINDOW.ago..).first)
        return [earlier, false]
      end

      [start(payload: kept, idempotency_key: key), true]
    end

    # Runs on the newest item of the feed, or a sample body for a webhook.
    def test!
      feed = @automation.rss_feed if @automation.rss?
      item = feed ? feed.rss_feed_items.order(published_at: :desc, created_at: :desc).first : nil
      start(rss_feed_item: item, test: true)
    end

    def start(rss_feed_item: nil, payload: {}, idempotency_key: nil, test: false)
      run = @automation.runs.create!(workspace_id: @automation.workspace_id, test: test, rss_feed_item: rss_feed_item,
                                     feed_item: feed_item_for(rss_feed_item), payload: payload,
                                     idempotency_key: idempotency_key, title: first_title(rss_feed_item, payload))
      AutomationRunJob.perform_later(run.id)
      run
    rescue ActiveRecord::RecordNotUnique
      # This automation already ran on this item.
      nil
    end

    private

    # Named from its item at once, so Recent runs can say what is running.
    def first_title(rss_feed_item, payload)
      title = rss_feed_item&.title.presence || (payload.present? && Source.from_payload(@automation, payload).title)
      title.presence&.to_s&.slice(0, 255)
    end

    # The Feed card for the same item, so the Feed can say an automation used it (spec 6.3).
    def feed_item_for(rss_feed_item)
      return unless rss_feed_item

      @automation.workspace.feed_items.find_by(source_type: "rss_item", source_id: rss_feed_item.id)
    end
  end
end
