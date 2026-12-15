# frozen_string_literal: true

# Serves Link in bio pages. Built on Metal with nothing else: no session,
# cookies, authentication or JSON, like the short-link redirects. It answers on
# BIO_PAGE_DOMAIN (/:handle) and at the root of a workspace's own domain.
#
# The sign-up form posts here too, and is the one thing that writes.
#
# The rendered page is kept in memory for a minute, so an edit shows within a
# minute, a scheduled link appears and disappears on time, and a busy page costs
# one memory read. Every request is still counted: there is no CDN in front.
class PublicBioPagesController < ActionController::Metal
  CACHE = ActiveSupport::Cache::MemoryStore.new(size: 32.megabytes, expires_in: 60.seconds)
  HANDLE = /\A[a-z0-9][a-z0-9_-]{1,28}[a-z0-9]\z/
  CSP = "default-src 'none'; img-src https: data:; style-src 'unsafe-inline'; font-src 'self'; base-uri 'none'; " \
        "form-action 'self'; frame-ancestors 'none'"
  # What the cache holds for a page: enough to answer and to count, no records.
  Entry = Struct.new(:page_id, :workspace_id, :html, :etag, :noindex, :state, :location, :report_path)

  NOT_FOUND = <<~HTML
    <!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="robots" content="noindex"><meta name="viewport" content="width=device-width, initial-scale=1"><title>Page not found</title></head>
    <body style="font-family:system-ui,sans-serif;max-width:32rem;margin:4rem auto;padding:0 1rem;color:#1f2937">
    <h1 style="font-size:1.25rem">This page doesn't exist</h1><p>Check the address, or ask whoever shared it for the right one.</p></body></html>
  HTML
  GONE = <<~HTML
    <!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="robots" content="noindex"><meta name="viewport" content="width=device-width, initial-scale=1"><title>Page turned off</title></head>
    <body style="font-family:system-ui,sans-serif;max-width:32rem;margin:4rem auto;padding:0 1rem;color:#1f2937">
    <h1 style="font-size:1.25rem">This page has been turned off</h1><p>It is no longer available.</p></body></html>
  HTML

  def self.forget_all
    CACHE.clear
  end

  # GET /:handle on the page domain.
  def show
    handle = params[:handle].to_s.downcase
    serve(HANDLE.match?(handle) ? entry_for(request.host.downcase, handle) : nil)
  end

  # GET / on a workspace domain that has a page.
  def root
    serve(entry_for(request.host.downcase, nil))
  end

  # GET / on the page domain.
  def home
    redirect("#{BioPages::Config.marketing_url}/link-in-bio", 302)
  end

  def robots
    headers["Content-Type"] = "text/plain; charset=utf-8"
    headers["Cache-Control"] = "public, max-age=3600"
    self.status = 200
    self.response_body = "User-agent: *\nAllow: /\nDisallow: /*/*\n"
  end

  def missing
    page(404, NOT_FOUND)
  end

  # GET /:handle/report and GET /report
  def report_form
    entry = entry_for(request.host.downcase, params[:handle].to_s.downcase.presence)
    return serve(entry) unless entry&.state == :live

    page(200, report_html(entry))
  end

  # POST /:handle/subscribe and POST /subscribe: the page's sign-up form.
  def subscribe
    entry = entry_for(request.host.downcase, params[:handle].to_s.downcase.presence)
    return page(404, NOT_FOUND) unless entry&.state == :live

    record = BioPage.includes(:workspace).find_by(id: entry.page_id)
    return page(404, NOT_FOUND) unless record&.signup_form&.enabled?

    result = BioPages::SignupIntake.new(record).call(request.request_parameters)
    notice = BioPages::NoticePage.new(record)
    case result.outcome
    when :invalid then page(422, notice.problem(result.errors))
    when :full then page(503, notice.full)
    else page(200, notice.thanks)
    end
  end

  # POST /:handle/report and POST /report
  def report
    entry = entry_for(request.host.downcase, params[:handle].to_s.downcase.presence)
    return page(404, NOT_FOUND) unless entry&.state == :live

    submitted = request.request_parameters
    BioPageReport.create(bio_page_id: entry.page_id, reason: submitted["reason"].to_s, details: submitted["details"].to_s.first(1_000))
    page(200, thanks_html)
  rescue StandardError => e
    Rails.logger.warn("[BioPages] Report not saved: #{e.class}")
    page(200, thanks_html)
  end

  private

  def entry_for(host, handle)
    key = "#{host}/#{handle}"
    found = CACHE.read(key)
    return found.presence if found

    entry, ttl = build_entry(host, handle)
    CACHE.write(key, entry || false, expires_in: ttl || 60.seconds)
    entry
  end

  # [Entry or nil, how long to keep it]
  def build_entry(host, handle)
    page = find_page(host, handle)
    return [nil, nil] unless page

    if page.handle != handle && handle
      # The handle changed within the last 30 days: send visitors to the new one.
      return [redirect_entry(page), nil]
    end
    return [redirect_entry(page), nil] if handle && page.custom_domain?
    return [Entry.new(page.id, page.workspace_id, nil, nil, true, :gone), nil] if gone?(page)
    return [nil, nil] unless page.status_published?

    rendered = BioPages::Renderer.new(page).call
    entry = Entry.new(page.id, page.workspace_id, rendered.html, Digest::MD5.hexdigest(rendered.html),
                      rendered.noindex, :live, nil, page.custom_domain? ? "/report" : "/#{page.handle}/report")
    [entry, ttl_until(rendered.next_change_at)]
  end

  def find_page(host, handle)
    if BioPages::Config.serves?(host)
      return unless handle

      BioPage.includes(:workspace, :short_link_domain, :avatar_asset).find_by(handle: handle) ||
        BioPage.includes(:workspace, :short_link_domain, :avatar_asset)
               .where(previous_handle: handle).where("handle_changed_at > ?", BioPages::Handles::HOLD_AFTER_CHANGE.ago).first
    else
      domain = ShortLinkDomain.serving.find_by(hostname: host)
      domain&.bio_page
    end
  end

  def gone?(page)
    page.status_disabled? || page.disabled_at.present? || page.workspace.suspended?
  end

  def redirect_entry(page)
    Entry.new(page.id, page.workspace_id, nil, nil, true, :redirect, page.url)
  end

  def ttl_until(time)
    return 60.seconds unless time

    (time - Time.current).clamp(1, 60).seconds
  end

  def serve(entry)
    return page(404, NOT_FOUND) unless entry
    return page(410, GONE) if entry.state == :gone
    return redirect(entry.location, 301) if entry.state == :redirect

    visit = BioPages::Source.resolve(query: request.query_parameters, agent: request.user_agent, referrer: request.referer)
    mark = BioPages::Source.known(visit.source) ? "?s=#{visit.source}" : ""
    body = entry.html.gsub(BioPages::Renderer::SOURCE_MARK, mark)
    etag = %("#{Digest::MD5.hexdigest("#{entry.etag}#{mark}")}")

    BioPages::Tracker.record(page_id: entry.page_id, workspace_id: entry.workspace_id, request: request, visit: visit) unless request.head?
    headers["ETag"] = etag
    headers["Cache-Control"] = "no-cache"
    headers["Content-Security-Policy"] = CSP
    headers["Referrer-Policy"] = "strict-origin-when-cross-origin"
    headers["X-Content-Type-Options"] = "nosniff"
    headers["X-Robots-Tag"] = "noindex" if entry.noindex
    if request.get_header("HTTP_IF_NONE_MATCH") == etag
      self.status = 304
      return self.response_body = ""
    end

    headers["Content-Type"] = "text/html; charset=utf-8"
    self.status = 200
    self.response_body = request.head? ? "" : body
  end

  def redirect(location, status)
    headers["Location"] = location
    headers["Cache-Control"] = "public, max-age=300" if status == 301
    self.status = status
    self.response_body = ""
  end

  def page(status, html)
    self.status = status
    headers["Content-Type"] = "text/html; charset=utf-8"
    headers["Cache-Control"] = "no-store"
    headers["X-Robots-Tag"] = "noindex"
    headers["Content-Security-Policy"] = CSP
    self.response_body = request.head? ? "" : html
  end

  def report_html(entry)
    options = BioPageReport::REASONS.map { |reason| %(<option value="#{reason}">#{reason.capitalize}</option>) }.join
    <<~HTML
      <!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="robots" content="noindex"><meta name="viewport" content="width=device-width, initial-scale=1"><title>Report this page</title></head>
      <body style="font-family:system-ui,sans-serif;max-width:32rem;margin:3rem auto;padding:0 1rem;color:#1f2937">
      <h1 style="font-size:1.25rem">Report this page</h1>
      <p>Tell us what is wrong with it. Olli Social reads every report.</p>
      <form method="post" action="#{ERB::Util.h(entry.report_path)}">
      <p><label>What is the problem?<br><select name="reason" required style="font:inherit;padding:.4rem">#{options}</select></label></p>
      <p><label>Anything we should know? (optional)<br><textarea name="details" rows="4" maxlength="1000" style="font:inherit;width:100%;padding:.4rem"></textarea></label></p>
      <p><button type="submit" style="font:inherit;padding:.5rem 1rem">Send report</button></p>
      </form></body></html>
    HTML
  end

  def thanks_html
    <<~HTML
      <!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="robots" content="noindex"><meta name="viewport" content="width=device-width, initial-scale=1"><title>Thank you</title></head>
      <body style="font-family:system-ui,sans-serif;max-width:32rem;margin:4rem auto;padding:0 1rem;color:#1f2937">
      <h1 style="font-size:1.25rem">Thank you</h1><p>We'll look at this page.</p></body></html>
    HTML
  end
end
