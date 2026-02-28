
# frozen_string_literal: true
module Linkedin
class OrganizationService
ORGANIZATION_ACLS_ENDPOINT = "/v2/organizationAcls"
ORGANIZATIONS_ENDPOINT = "/v2/organizations"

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
  data = @client.get("#{ORGANIZATIONS_ENDPOINT}/#{org_id}", params: {  
    projection: "(id,localizedName,localizedDescription,vanityName,logoV2,organizationType)"  
  })

  {  
    id: data["id"],  
    name: data["localizedName"],  
    description: data["localizedDescription"],  
    vanity_name: data["vanityName"],  
    logo_url: extract_logo_url(data),  
    organization_type: data["organizationType"]  
  }  
rescue Faraday::ResourceNotFound  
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
  org_urn = acl["organization"]  
  return nil unless org_urn

  org_urn.split(":").last  
end

def extract_logo_url(data)  
  elements = data.dig("logoV2", "original~", "elements") || []  
  elements.dig(0, "identifiers", 0, "identifier")  
end  
end
end
