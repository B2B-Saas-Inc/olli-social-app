# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Short link settings", :short_links do
  let(:workspace) { create(:workspace) }
  let(:admin) { member_of(workspace, role: :admin) }
  let(:member) { member_of(workspace) }
  let(:path) { "/v1/workspaces/#{workspace.slug}/short_link_settings" }

  it "shows every member the domain, the default and the UTM values" do
    get path, headers: auth_headers_for(member)

    expect(response).to have_http_status(:ok)
    data = response.parsed_body["data"]
    expect(data).to include("enabled" => true, "host" => "olli.link", "shorten_by_default" => true, "branded_domains_allowed" => false)
    expect(data.dig("utm", "utm_source")).to eq("value" => "{network_company}", "override" => false)
    expect(data.dig("utm", "utm_source_platform", "value")).to eq("{network}")
    expect(data["utm"].keys.size).to eq(9)
  end

  it "lets an admin change UTM values and the default" do
    patch path, headers: auth_headers_for(admin), as: :json, params: {
      short_link_settings: { shorten_by_default: false, utm: { utm_medium: { value: "organic-social", override: true },
                                                               utm_term: { value: "{author}", override: false } } }
    }

    expect(response).to have_http_status(:ok)
    utm = workspace.reload.settings["utm"]
    expect(utm["utm_medium"]).to eq("value" => "organic-social", "override" => true)
    expect(utm["utm_term"]["value"]).to eq("{author}")
    expect(utm["utm_source"]["value"]).to eq("{network_company}")
    expect(workspace.settings.dig("short_links", "shorten_by_default")).to be(false)
  end

  it "refuses unknown fields" do
    patch path, headers: auth_headers_for(admin), as: :json, params: { short_link_settings: { utm: { utm_source: { value: "{secret}" } } } }

    expect(response).to have_http_status(:unprocessable_content)
  end

  it "doesn't let a member change them" do
    patch path, headers: auth_headers_for(member), as: :json, params: { short_link_settings: { shorten_by_default: false } }

    expect(response).to have_http_status(:forbidden)
  end

  it "only lets a Team workspace choose its own domain", :aggregate_failures do
    domain = create(:short_link_domain, workspace: workspace, hostname: "go.brand.com", status: :active)

    patch path, headers: auth_headers_for(admin), as: :json, params: { short_link_settings: { domain_id: domain.id } }
    expect(response).to have_http_status(:payment_required)
    expect(response.parsed_body.dig("error", "code")).to eq("plan_limit")

    put_on_plan(workspace, "team")
    patch path, headers: auth_headers_for(admin), as: :json, params: { short_link_settings: { domain_id: domain.id } }
    expect(response.parsed_body.dig("data", "host")).to eq("go.brand.com")
  end
end
