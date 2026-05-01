class VisitorSessionSerializer
  include JSONAPI::Serializer

  attributes :visitor_id, :email, :company, :linkedin_url,
             :page_view_count, :first_seen_at, :last_seen_at,
             :enriched_at, :referrer_source, :job_title,
             :enrichment_provider, :created_at

  attribute :enriched do |session|
    session.enriched?
  end
end
