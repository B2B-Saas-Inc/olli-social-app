# frozen_string_literal: true

module BioPages
  # Records one visit to a page. One INSERT, and a failure is logged and never
  # stops the page from loading.
  module Tracker
    def self.record(page_id:, workspace_id:, request:, visit:)
      agent = request.user_agent.to_s
      BioPageView.insert({ bio_page_id: page_id, workspace_id: workspace_id, viewed_at: Time.current,
                           source: visit.source, referrer_host: visit.referrer_host, utm_source: visit.utm_source,
                           utm_medium: visit.utm_medium, utm_campaign: visit.utm_campaign,
                           country: Geo::Country.lookup(Rack::Attack.client_ip(request)),
                           device: ShortLinks::Agent.device(agent), in_app: visit.in_app,
                           visitor_hash: VisitorHash.for(request, scope: page_id),
                           bot: ShortLinks::Agent.bot?(agent) || ShortLinks::Agent.prefetch?(request.env) })
    rescue StandardError => e
      Rails.logger.warn("[BioPages] View not recorded for #{page_id}: #{e.class}")
    end
  end
end
