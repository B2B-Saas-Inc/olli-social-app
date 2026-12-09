# frozen_string_literal: true

class DeliverSlackAmplificationJob < ApplicationJob
  queue_as :integrations

  def perform(id)
    request = SlackAmplification.find_by(id: id)
    return unless request

    links = claim(request)
    return unless links

    service = request.channel_service
    service.post_message(channel_id: request.channel_id, text: request.rendered_message(links))
    request.update!(status: "sent")
  rescue Social::Composer::Invalid, Slack::ApiClient::SlackApiError => e
    record_failure(request, "failed", e)
  rescue Faraday::Error, JSON::ParserError => e
    record_failure(request, "unconfirmed", e)
  end

  private

  # Commit the card and claim together, before asking Slack to post. Duplicate
  # jobs (including one after a lost response) cannot create another of either.
  def claim(request)
    request.with_lock do
      next unless request.status == "pending"

      events = request.calendar_events.order(:id).to_a
      next if events.any? { |e| e.status_scheduled? || e.status_publishing? }

      live = events.select { |e| e.status_published? && e.published_at && e.external_post_id.present? && e.external_post_url.to_s.match?(%r{\Ahttps://[^\s<>]+\z}) }
      unless live.any? && SlackAmplification.permitted?(request.workspace, request.user)
        request.update!(status: "skipped")
        next
      end

      links = live.uniq(&:external_post_url).map { |e| { platform: e.platform, name: e.social_account&.name, url: e.external_post_url } }
      first = live.first
      request.workspace.amplification_posts.create!(submitted_by: request.user, platform: first.platform,
                                                    original_post_id: first.external_post_id, post_url: first.external_post_url,
                                                    content_preview: Mentions::Renderer.display(first.content),
                                                    live_links: links)
      request.update!(status: "sending")
      links
    end
  end

  def record_failure(request, status, error)
    request.update!(status: status)
    Rails.error.report(error, handled: true, context: { slack_amplification_id: request.id })
  end
end
