
# frozen_string_literal: true
module Linkedin
class OrganizationService
# organizationAcls is v2-only (no REST equivalent); LinkedIn-Version header
# is silently ignored for /v2/* paths so it's safe to use alongside v202603.
ORGANIZATION_ACLS_ENDPOINT = "/v2/organizationAcls"
# organizations details available on both v2 and REST; use REST for consistency.
ORGANIZATIONS_ENDPOINT = "/rest/organizations"

def initialize(integration)  
  @client = ApiClient.new(integration)  
  @integration = integration  
end

def fetch_organizations
  acls = fetch_organization_acls
  org_ids = acls.map { |acl| extract_org_id(acl) }.compact
  return [] if org_ids.empty?

  # Batch multiGet — one request for all orgs, avoids per-org rate limit hits
  fetch_organizations_batch(org_ids)
end

def fetch_organization_details(org_id)
  results = fetch_organizations_batch([org_id])
  results.first
rescue StandardError
  nil
end

private

def fetch_organization_acls
  data = @client.get(ORGANIZATION_ACLS_ENDPOINT, params: {
    q: "roleAssignee",
    role: "ADMINISTRATOR",
    state: "APPROVED",
    projection: "(elements*(organization,roleAssignee))"
  })

  data["elements"] || []
end

def extract_org_id(acl)
  # v2 API returns "organization" as the URN field (e.g. "urn:li:organization:12345")
  org_urn = acl["organization"]
  return nil unless org_urn

  org_urn.split(":").last
end

def fetch_organizations_batch(org_ids)
  # v2 batch multiGet: GET /v2/organizations?ids=List(id1,id2,...)
  # Returns { "results": { "id1": { org data }, ... } }
  ids_param = "List(#{org_ids.join(',')})"
  data = @client.get("/v2/organizations", params: { ids: ids_param })

  results = data["results"] || {}
  results.map do |org_id, org_data|
    next nil unless org_data.is_a?(Hash)
    {
      id: org_id,
      name: org_data["localizedName"],
      description: org_data.dig("description", "localized")&.values&.first,
      vanity_name: org_data["vanityName"],
      logo_url: extract_logo_url(org_data),
      organization_type: org_data["organizationType"]
    }
  end.compact
rescue Faraday::ResourceNotFound, Faraday::ClientError
  []
end

def extract_logo_url(data)
  # REST API returns logoV2 with a different structure
  data.dig("logoV2", "original~", "elements", 0, "identifiers", 0, "identifier") ||
    data.dig("logoV2", "cropped~", "elements", 0, "identifiers", 0, "identifier")
end  
end
end
