# frozen_string_literal: true

# Sends a short link's visitor on to where it goes. Built on Metal with nothing
# else: no session, cookies, authentication or JSON, so the redirect is quick.
# The route only reaches here on a short-link host (ShortLinks::Hosts).
class ShortLinkRedirectsController < ActionController::Metal
  CODE = /\A[A-Za-z0-9]{4,16}\z/
  CACHE = ActiveSupport::Cache::MemoryStore.new(size: 16.megabytes, expires_in: 60.seconds)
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

  Link = Struct.new(:id, :workspace_id, :network, :target_url, :off, :bio)
  # What a Link in bio link needs at click time, since the visitor's source is not known before.
  Bio = Struct.new(:destination_url, :utm, :workspace_slug, :handle)

  def self.forget_all
    CACHE.clear
  end

  # GET /:code and HEAD /:code on a short-link host. On a Link in bio host the
  # path is /:handle/:code, and ?s= says where the visitor of the page came from.
  def show
    code = params[:code].to_s
    link = CODE.match?(code) ? lookup(request.host.downcase, code) : nil
    return page(404, NOT_FOUND) unless link
    return page(410, GONE) if link.off

    source = BioPages::Source.known(request.query_parameters["s"])
    record_click(link, source) if request.method == "GET"
    headers["Location"] = target_for(link, source)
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

    row = ShortLink.joins(:workspace).left_joins(bio_item: :bio_page).where(host: host, code: code)
                   .pick(:id, :workspace_id, :network, :target_url, :disabled_at, "workspaces.suspended_at",
                         :destination_url, "workspaces.slug", "bio_pages.handle", "bio_pages.disabled_at")
    link = row && build_link(row)
    # A miss is remembered too, so a guessed code costs one query a minute.
    CACHE.write(key, link || false)
    link
  end

  def build_link(row)
    off = row[4].present? || row[5].present? || row[9].present?
    bio = nil
    if row[2] == "bio"
      workspace = Workspace.find_by(id: row[1])
      bio = Bio.new(row[6], ShortLinks::Settings.new(workspace).utm, row[7], row[8]).freeze if workspace
    end
    Link.new(row[0], row[1], row[2], row[3], off, bio).freeze
  end

  # The destination. A Link in bio link is tagged now, with the page's source.
  def target_for(link, source)
    return link.target_url unless link.bio

    BioPages::Click.target(link.bio, source)
  end

  # One INSERT. A failure is logged and never stops the visitor.
  def record_click(link, source)
    agent = request.user_agent.to_s
    ShortLinkClick.insert({ short_link_id: link.id, workspace_id: link.workspace_id, clicked_at: Time.current,
                            network: link.network, referrer_host: referrer_host, device: ShortLinks::Agent.device(agent),
                            bot: ShortLinks::Agent.bot?(agent) || ShortLinks::Agent.prefetch?(request.env),
                            source: source, country: Geo::Country.lookup(Rack::Attack.client_ip(request)),
                            visitor_hash: BioPages::VisitorHash.for(request, scope: link.workspace_id) })
  rescue StandardError => e
    Rails.logger.warn("[ShortLinks] Click not recorded for #{link.id}: #{e.class}")
  end

  def referrer_host
    host = URI.parse(request.referer.to_s).host
    host.downcase.delete_prefix("www.").first(255) if host
  rescue URI::InvalidURIError
    nil
  end

  def page(status, html)
    self.status = status
    headers["Content-Type"] = "text/html; charset=utf-8"
    headers["Cache-Control"] = "no-store"
    headers["X-Robots-Tag"] = "noindex"
    self.response_body = request.method == "HEAD" ? "" : html
  end
end
