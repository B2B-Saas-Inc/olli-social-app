# frozen_string_literal: true

class CompanyInboxSyncJob < ApplicationJob
  queue_as :integrations
  limits_concurrency to: 1, key: ->(id) { id }, duration: 10.minutes

  def perform(id)
    box = CompanyMailbox.find_by(id: id)
    return unless box && !box.retry_at&.future?
    # X bills every call. The mailbox is kept for when the plan includes X again.
    return if box.platform == "twitter" && !Social::XAccess.allowed?(box.workspace)

    8.times do
      return unless box.reload.enabled?

      cursor = box.checkpoint
      events, following = box.adapter.page(cursor)
      box.with_lock do
        return unless box.enabled? && box.checkpoint == cursor

        events.each { |event| import(box, event) if event[:occurred_at].between?(7.days.ago, Time.current) }
        box.update!(checkpoint: following, retry_at: nil, last_sync_at: following.empty? ? Time.current : box.last_sync_at)
      end
      break if following.empty?
    end
  rescue ActiveRecord::RecordNotFound
    nil # Opt-out raced the fetch. Never recreate it.
  rescue Faraday::Error, JSON::ParserError, KeyError, ArgumentError, Social::PublishError => e
    # Exception bodies may include private text. Do not log or re-raise them.
    if e.respond_to?(:response_status) && [401, 403].include?(e.response_status) &&
       !(box.platform == "youtube" && e.response_status == 403)
      box.destroy!
    else
      seconds = e.respond_to?(:response_headers) && e.response_headers.to_h["retry-after"].to_i
      box.update!(retry_at: [seconds || 0, 300].max.seconds.from_now)
    end
  end

  private

  def import(box, event)
    thread = box.company_conversations.find_or_initialize_by(external_id: event.fetch(:thread))
    return if thread.persisted? && thread.peer != event[:peer]

    time = event.fetch(:occurred_at)
    thread.peer = event.fetch(:peer)
    thread.last_activity_at = [thread.last_activity_at, time].compact.max
    thread.last_inbound_at = [thread.last_inbound_at, time].compact.max if event[:direction] == "inbound"
    thread.save! if thread.changed?
    msg = thread.company_messages.find_or_initialize_by(external_id: event.fetch(:external_id))
    msg.assign_attributes(direction: event.fetch(:direction), occurred_at: time, outcome: "confirmed")
    msg.body = event.fetch(:text) unless msg.body == event.fetch(:text)
    msg.save! if msg.changed?
  end
end
