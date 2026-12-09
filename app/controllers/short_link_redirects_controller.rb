# frozen_string_literal: true

# Sends a short link's visitor on to where it goes. Built on Metal with nothing
# else: no session, cookies, authentication or JSON, so the redirect is quick.
# The route only reaches here on a short-link host (ShortLinks::Hosts).
class ShortLinkRedirectsController < ActionController::Metal
  CODE = /\A[A-Za-z0-9]{4,16}\z/
  CACHE = ActiveSupport::Cache::MemoryStore.new(size: 16.megabytes, expires_in: 60.seconds)
  # Link checkers, preview fetchers and crawlers. They still get the redirect
  # (so preview cards show the destination page), but their clicks are marked.
  BOTS = %r{bot\b|bot/|crawl|spider|slurp|facebookexternalhit|facebot|embedly|preview|whatsapp|telegram|slack|discord|skype|
          vkshare|pinterest|bitly|curl|wget|python|okhttp|go-http|java/|headless|lighthouse|monitor|scan|fetch}xi
  NOT_FOUND = <<~HTML
    <!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="robots" content="noindex"><title>Link not found</title></head>
    <body style="font-family:system-ui,sans-serif;max-width:32rem;margin:4rem auto;padding:0 1rem;color:#1f2937">
    <h1 style="font-size:1.25rem">This link doesn't exist</h1><p>Check that it was copied in full.</p></body></html>
  HTML
  GONE = <<~HTML
    <!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="robots" content="noindex"><title>Link turned off</title></head>
    <body style="font-family:system-ui,sans-serif;max-width:32rem;margin:4rem auto;padding:0 1rem;color:#1f2937">
    <h1 style="font-size:1.25rem">This link has been turned off</h1><p>It no longer goes anywhere.</p></body></html>
  HTML

  Link = Struct.new(:id, :workspace_id, :network, :target_url, :off)

  def self.forget_all
    CACHE.clear
  end

  # GET /:code and HEAD /:code on a short-link host.
  def show
    code = params[:code].to_s
    link = CODE.match?(code) ? lookup(request.host.downcase, code) : nil
    return page(404, NOT_FOUND) unless link
    return page(410, GONE) if link.off

    record_click(link) if request.method == "GET"
    headers["Location"] = link.target_url
    headers["Cache-Control"] = "private, max-age=0"
    headers["X-Robots-Tag"] = "noindex"
    headers["Referrer-Policy"] = "no-referrer-when-downgrade"
    self.status = 302
    self.response_body = ""
  end

  # Any other path on a short-link host. Olli's own domain sends its home page
  # to Olli's site; a workspace's domain has nothing there.
  def missing
    if request.path == "/" && request.host.casecmp?(ShortLinks::Config.default_host.to_s)
      headers["Location"] = ENV.fetch("MARKETING_URL", "https://ollisocial.com")
      self.status = 302
      return self.response_body = ""
    end

    page(404, NOT_FOUND)
  end

  private

  def lookup(host, code)
    key = "#{host}/#{code}"
    found = CACHE.read(key)
    return found.presence if found

    row = ShortLink.joins(:workspace).where(host: host, code: code)
                   .pick(:id, :workspace_id, :network, :target_url, :disabled_at, "workspaces.suspended_at")
    link = row && Link.new(row[0], row[1], row[2], row[3], row[4].present? || row[5].present?).freeze
    # A miss is remembered too, so a guessed code costs one query a minute.
    CACHE.write(key, link || false)
    link
  end

  # One INSERT. A failure is logged and never stops the visitor.
  def record_click(link)
    agent = request.user_agent.to_s
    ShortLinkClick.insert({ short_link_id: link.id, workspace_id: link.workspace_id, clicked_at: Time.current,
                            network: link.network, referrer_host: referrer_host, device: device(agent),
                            bot: agent.empty? || BOTS.match?(agent) })
  rescue StandardError => e
    Rails.logger.warn("[ShortLinks] Click not recorded for #{link.id}: #{e.class}")
  end

  def referrer_host
    host = URI.parse(request.referer.to_s).host
    host.downcase.delete_prefix("www.").first(255) if host
  rescue URI::InvalidURIError
    nil
  end

  def device(agent)
    return "tablet" if agent.match?(/iPad|Tablet|PlayBook|Silk/i) || (agent.include?("Android") && agent.exclude?("Mobile"))
    return "mobile" if agent.match?(/Mobi|iPhone|iPod|Android|Windows Phone/i)
    return "desktop" if agent.match?(/Windows|Macintosh|X11|CrOS|Linux/i)

    "other"
  end

  def page(status, html)
    self.status = status
    headers["Content-Type"] = "text/html; charset=utf-8"
    headers["Cache-Control"] = "no-store"
    headers["X-Robots-Tag"] = "noindex"
    self.response_body = request.method == "HEAD" ? "" : html
  end
end
