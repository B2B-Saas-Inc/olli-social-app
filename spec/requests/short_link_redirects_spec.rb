# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Short link redirects", :short_links do
  let(:link) { create(:short_link, code: "Ab12cd3", target_url: "https://example.com/p?utm_source=linkedin") }

  def visit(path, host: "olli.link", headers: {})
    host! host
    get path, headers: headers
  end

  it "sends the visitor on and records the click without who they are" do
    visit "/#{link.code}", headers: { "User-Agent" => "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) Mobile",
                                      "Referer" => "https://www.linkedin.com/feed/" }

    expect(response).to have_http_status(:found)
    expect(response.headers["Location"]).to eq("https://example.com/p?utm_source=linkedin")
    expect(response.headers["Cache-Control"]).to include("private")
    click = ShortLinkClick.sole
    expect(click).to have_attributes(short_link_id: link.id, network: "linkedin", referrer_host: "linkedin.com", device: "mobile", bot: false)
    expect(click.attributes.keys).not_to include("ip_address", "user_agent")
  end

  it "marks clicks from preview fetchers as bots, and still redirects them" do
    visit "/#{link.code}", headers: { "User-Agent" => "LinkedInBot/1.0 (compatible; Mozilla/5.0; Apache-HttpClient +http://www.linkedin.com)" }

    expect(response).to have_http_status(:found)
    expect(ShortLinkClick.sole.bot).to be(true)
  end

  it "answers 404 for a code that doesn't exist, and never redirects" do
    visit "/Zz99999"

    expect(response).to have_http_status(:not_found)
    expect(response.headers["Location"]).to be_nil
  end

  it "answers 410 for a disabled link and for a suspended workspace's links", :aggregate_failures do
    link.disable!("phishing")
    visit "/#{link.code}"
    expect(response).to have_http_status(:gone)

    other = create(:short_link, code: "Qw34er5")
    other.workspace.update!(suspended_at: Time.current)
    visit "/#{other.code}"
    expect(response).to have_http_status(:gone)
    expect(ShortLinkClick.count).to eq(0)
  end

  it "serves a workspace's domain, even after it is retired" do
    domain = create(:short_link_domain, hostname: "go.brand.com", status: :retired)
    branded = create(:short_link, workspace: domain.workspace, short_link_domain: domain, host: "go.brand.com", code: "Br4nd01")

    visit "/#{branded.code}", host: "go.brand.com"

    expect(response).to have_http_status(:found)
  end

  it "doesn't serve a link on another host" do
    create(:short_link_domain, hostname: "go.brand.com", status: :active)

    visit "/#{link.code}", host: "go.brand.com"

    expect(response).to have_http_status(:not_found)
  end

  it "keeps the app's API off short-link hosts" do
    visit "/v1/workspaces"

    expect(response).to have_http_status(:not_found)
    expect(response.media_type).to eq("text/html")
  end

  it "sends Olli's short domain's home page to Olli's site" do
    visit "/"

    expect(response).to redirect_to("https://ollisocial.com")
  end

  it "leaves other hosts to the app" do
    visit "/up", host: "api.ollisocial.com"

    expect(response).to have_http_status(:ok)
  end
end
