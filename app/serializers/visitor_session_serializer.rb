class VisitorSessionSerializer
  include JSONAPI::Serializer

  attributes :visitor_id, :email, :company, :linkedin_url,
             :page_view_count, :first_seen_at, :last_seen_at,
             :enriched_at, :referrer_source, :job_title,
             :enrichment_provider, :created_at

  attribute :enriched do |session|
    session.enriched?
  end

  # Only the detail view asks for these. IP address and user agent stay out.
  attribute :recent_page_views, if: proc { |_session, params| params[:include_recent_page_views] } do |session|
    session.recent_page_views.map do |view|
      { url: view.url, referrer: view.referrer.presence, referrer_source: view.referrer_source,
        visited_at: view.created_at }
    end
  end
end
