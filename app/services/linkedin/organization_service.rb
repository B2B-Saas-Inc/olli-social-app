
# frozen_string_literal: true
module Linkedin
class OrganizationService
ORGANIZATION_ACLS_ENDPOINT = "/rest/organizationAcls"
ORGANIZATIONS_ENDPOINT = "/rest/organizations"

def initialize(integration)  
  @client = ApiClient.new(integration)  
  @integration = integration  
end

def fetch_organizations  
  acls = fetch_organization_acls  
  org_ids = acls.map { |acl| extract_org_id(acl) }.compact

  org_ids.map { |id| fetch_organization_details(id) }.compact  
end

def fetch_organization_details(org_id)
  # REST API: use numeric ID directly (no URN in path — colons aren't valid)
  data = @client.get("#{ORGANIZATIONS_ENDPOINT}/#{org_id}")

  {
    id: org_id,
    name: data["localizedName"] || data["name"],
    description: data["localizedDescription"],
    vanity_name: data["vanityName"],
    logo_url: extract_logo_url(data),
    organization_type: data["organizationType"]
  }
rescue Faraday::ResourceNotFound, Faraday::ClientError
  nil
end

private

def fetch_organization_acls
  linkedin_user_id = @integration.platform_settings&.fetch("linkedin_user_id", nil)
  return [] if linkedin_user_id.blank?

  data = @client.get(ORGANIZATION_ACLS_ENDPOINT, params: {
    q: "roleAssignee",
    roleAssignee: "urn:li:person:#{linkedin_user_id}",
    role: "ADMINISTRATOR",
    state: "APPROVED"
  })

  data["elements"] || []
end

def extract_org_id(acl)
  # REST API returns organizationUrn (e.g. "urn:li:organization:12345")
  org_urn = acl["organizationUrn"] || acl["organization"]
  return nil unless org_urn

  org_urn.split(":").last
end

def extract_logo_url(data)
  # REST API returns logoV2 with a different structure
  data.dig("logoV2", "original~", "elements", 0, "identifiers", 0, "identifier") ||
    data.dig("logoV2", "cropped~", "elements", 0, "identifiers", 0, "identifier")
end  
end
end
