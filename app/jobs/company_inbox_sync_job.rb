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
  rescue Faraday::Error, JSON::ParserError, KeyError, ArgumentError, Social::PublishError, CircuitBreaker::CircuitOpenError => e
    # Exception bodies may include private text. Do not log or re-raise them.
    status = e.respond_to?(:response_status) ? e.response_status : nil
    # A refused comment read can be one post or a quota, not a withdrawn grant.
    comments = (box.checkpoint["channel"] || box.channels.first) == "comments"
    if status == 401 || (status == 403 && !comments)
      box.destroy!
    else
      seconds = e.respond_to?(:response_headers) && e.response_headers.to_h["retry-after"].to_i
      box.update!(retry_at: [seconds || 0, 300].max.seconds.from_now)
    end
  end

  private

  def import(box, event)
    thread = box.company_conversations.find_or_initialize_by(external_id: event.fetch(:thread))
    channel = event.fetch(:channel, "messages")
    return if thread.persisted? && (thread.kind != channel || (channel == "messages" && thread.peer != event[:peer]))

    time = event.fetch(:occurred_at)
    thread.kind = channel
    # A reply can arrive before the comment it answers, which names the thread.
    lead = channel == "messages" || event[:root]
    inbound = event[:direction] == "inbound"
    thread.peer = event.fetch(:peer) if thread.new_record? || lead
    thread.name = event[:name].to_s.truncate(120) if lead && event[:name].present?
    thread.avatar = picture(event[:avatar]) if lead && inbound && picture(event[:avatar])
    thread.title = event[:title] if event[:title]
    thread.url = event[:url] if event[:url]
    thread.last_activity_at = [thread.last_activity_at, time].compact.max
    thread.last_inbound_at = [thread.last_inbound_at, time].compact.max if inbound
    thread.save! if thread.changed?
    msg = thread.company_messages.find_or_initialize_by(external_id: event.fetch(:external_id))
    msg.assign_attributes(direction: event.fetch(:direction), occurred_at: time, outcome: "confirmed", sender: event[:sender],
                          avatar: (picture(event[:avatar]) if inbound))
    msg.body = event.fetch(:text) unless msg.body == event.fetch(:text)
    msg.save! if msg.changed?
  end

  # A profile picture is shown only from an https address the network supplied.
  def picture(url)
    url if url.is_a?(String) && url.length <= 2000 && url.match?(%r{\Ahttps://\S+\z})
  end
end
