# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Link in bio API", :bio_pages, :short_links do
  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:admin) { member_of(workspace, role: :admin) }
  let(:member) { member_of(workspace) }
  let(:base) { "/v1/workspaces/#{workspace.slug}/bio_page" }

  def json = response.parsed_body

  describe "making and editing the page" do
    it "offers a free handle before the page exists", :aggregate_failures do
      get base, headers: auth_headers_for(member)

      expect(response).to have_http_status(:ok)
      expect(json["data"]).to be_nil
      expect(json["suggestion"]).to be_present
    end

    it "lists the accounts the member can post to as profiles to add", :aggregate_failures do
      create(:bio_page, workspace: workspace)
      create(:social_account, platform_name: "twitter", workspace: workspace, user: admin, handle: "acme", name: "Acme on X")
      create(:social_account, platform_name: "linkedin", workspace: workspace, user: admin, name: "Alex Doe")
      create(:social_account, platform_name: "instagram", workspace: workspace, user: create(:user), handle: "someoneelse")

      get "#{base}/profiles", headers: auth_headers_for(admin)

      expect(response).to have_http_status(:ok)
      profiles = json["data"].index_by { |profile| profile["network"] }
      expect(profiles.keys).to contain_exactly("x", "linkedin")
      expect(profiles["x"]).to include("url" => "https://x.com/acme", "name" => "Acme on X")
      expect(profiles["linkedin"]).to include("url" => nil)
    end

    it "repairs a link that has no short link when the page is saved", :aggregate_failures do
      page = create(:bio_page, workspace: workspace, status: :published)
      link = create(:bio_item, bio_page: page, workspace: workspace, title: "Old link", url: "https://example.com/old")
      ShortLink.where(bio_item_id: link.id).delete_all

      patch base, headers: auth_headers_for(admin), as: :json, params: { display_name: "Saved" }

      expect(response).to have_http_status(:ok)
      expect(ShortLink.where(bio_item_id: link.id, host: page.host, disabled_at: nil)).to exist
    end

    it "lets an admin make the page, and refuses a second one", :aggregate_failures do
      post base, headers: auth_headers_for(admin), as: :json, params: { handle: "Acme-Co", display_name: "Acme" }

      expect(response).to have_http_status(:created)
      expect(json["data"]).to include("handle" => "acme-co", "status" => "draft", "url" => "https://olli.social/acme-co")
      post base, headers: auth_headers_for(admin), as: :json, params: { handle: "other-one" }
      expect(response).to have_http_status(:conflict)
    end

    it "refuses a reserved or taken handle", :aggregate_failures do
      create(:bio_page, handle: "taken1")
      post base, headers: auth_headers_for(admin), as: :json, params: { handle: "instagram" }
      expect(response).to have_http_status(:unprocessable_content)

      post base, headers: auth_headers_for(admin), as: :json, params: { handle: "taken1" }
      expect(response).to have_http_status(:unprocessable_content)
    end

    it "doesn't let a member make or change the page", :aggregate_failures do
      post base, headers: auth_headers_for(member), as: :json, params: { handle: "acme-co" }
      expect(response).to have_http_status(:forbidden)

      page = create(:bio_page, workspace: workspace)
      patch base, headers: auth_headers_for(member), as: :json, params: { display_name: "Mine now" }
      expect(response).to have_http_status(:forbidden)
      expect(page.reload.display_name).not_to eq("Mine now")
    end

    it "shows every member the page, and keeps another workspace's page out of sight", :aggregate_failures do
      create(:bio_page, workspace: workspace, handle: "ours1")
      create(:bio_page, handle: "theirs1")

      get base, headers: auth_headers_for(member)

      expect(json.dig("data", "handle")).to eq("ours1")
    end

    it "changes the text, theme and noindex, and refuses a theme it does not know", :aggregate_failures do
      create(:bio_page, workspace: workspace)
      patch base, headers: auth_headers_for(admin), as: :json,
                  params: { display_name: "New name", bio: "Hello", theme: { preset: "dark", shape: "pill" }, noindex: true }

      expect(response).to have_http_status(:ok)
      expect(json["data"]).to include("display_name" => "New name", "bio" => "Hello", "noindex" => true)
      expect(json["data"]["theme"]).to include("preset" => "dark", "shape" => "pill")

      patch base, headers: auth_headers_for(admin), as: :json, params: { theme: { preset: "neon" } }
      expect(response).to have_http_status(:unprocessable_content)
    end

    it "publishes a draft page" do
      page = create(:bio_page, workspace: workspace, status: "draft", published_at: nil)
      patch base, headers: auth_headers_for(admin), as: :json, params: { status: "published" }

      expect(response).to have_http_status(:ok)
      expect(page.reload).to be_status_published
    end

    it "makes the links when a page is published, so they work at once" do
      page = create(:bio_page, workspace: workspace)
      item = create(:bio_item, bio_page: page)

      expect(ShortLink.where(bio_item: item, host: "olli.social").count).to eq(1)
    end

    it "does not edit a page Olli turned off" do
      create(:bio_page, workspace: workspace).disable!("abuse")
      patch base, headers: auth_headers_for(admin), as: :json, params: { display_name: "Back again" }

      expect(response).to have_http_status(:forbidden)
    end

    it "keeps the whole API closed while the module is off" do
      allow(FeatureFlagService).to receive(:evaluate).and_return({})
      get base, headers: auth_headers_for(member)

      expect(response).to have_http_status(:not_found)
    end
  end

  describe "handles" do
    it "says whether a handle is free", :aggregate_failures do
      create(:bio_page, handle: "acme")
      get "#{base}/handle_check", headers: auth_headers_for(admin), params: { handle: "Acme" }
      expect(json["data"]).to include("available" => false, "message" => "That handle is taken.")

      get "#{base}/handle_check", headers: auth_headers_for(admin), params: { handle: "fresh-name" }
      expect(json["data"]).to include("available" => true)
    end
  end

  describe "custom domain" do
    let(:domain) { create(:short_link_domain, workspace: workspace, hostname: "bio.acme.com", status: :active, purpose: :bio_page) }

    before { create(:bio_page, workspace: workspace) }

    it "needs the Team plan", :aggregate_failures do
      patch base, headers: auth_headers_for(admin), as: :json, params: { short_link_domain_id: domain.id }

      expect(response).to have_http_status(:payment_required)
      expect(json.dig("error", "details", "feature")).to eq("branded_short_links")
    end

    it "takes the workspace's own active domain on Team, and nobody else's", :aggregate_failures do
      put_on_plan(workspace, "team")
      other = create(:short_link_domain, hostname: "bio.other.com", status: :active, purpose: :bio_page)

      patch base, headers: auth_headers_for(admin), as: :json, params: { short_link_domain_id: other.id }
      expect(response).to have_http_status(:unprocessable_content)

      patch base, headers: auth_headers_for(admin), as: :json, params: { short_link_domain_id: domain.id }
      expect(response).to have_http_status(:ok)
      expect(json["data"]).to include("url" => "https://bio.acme.com/", "custom_domain" => true)
    end
  end

  describe "links" do
    let!(:page) { create(:bio_page, workspace: workspace) }
    let(:items) { "#{base}/items" }

    it "adds, edits, reorders and removes links, keeping a short link for each", :aggregate_failures do
      post items, headers: auth_headers_for(admin), as: :json, params: { kind: "link", title: "Blog", url: "https://example.com/blog" }
      expect(response).to have_http_status(:created)
      first = json["data"]["items"].first
      expect(ShortLink.where(bio_item_id: first["id"]).count).to eq(1)

      post items, headers: auth_headers_for(admin), as: :json, params: { kind: "header", title: "Latest" }
      second = json["data"]["items"].last

      post "#{items}/reorder", headers: auth_headers_for(admin), as: :json, params: { ids: [second["id"], first["id"]] }
      expect(json["data"]["items"].pluck("id")).to eq([second["id"], first["id"]])

      patch "#{items}/#{first["id"]}", headers: auth_headers_for(admin), as: :json, params: { title: "Our blog", url: "https://example.com/new" }
      expect(response).to have_http_status(:ok)
      expect(ShortLink.where(bio_item_id: first["id"]).pluck(:destination_url)).to contain_exactly("https://example.com/blog", "https://example.com/new")

      delete "#{items}/#{second["id"]}", headers: auth_headers_for(admin)
      expect(json["data"]["items"].size).to eq(1)
    end

    it "refuses an address that isn't a public web address", :aggregate_failures do
      ["http://localhost/x", "javascript:alert(1)", "https://10.0.0.1/", "https://olli.link/abc1234"].each do |url|
        post items, headers: auth_headers_for(admin), as: :json, params: { kind: "link", title: "Bad", url: url }
        expect(response).to have_http_status(:unprocessable_content), url
      end
      expect(BioItem.count).to eq(0)
    end

    it "takes an email icon as a mailto address" do
      post items, headers: auth_headers_for(admin), as: :json, params: { kind: "social", network: "email", url: "mailto:hi@acme.com" }

      expect(response).to have_http_status(:created)
    end

    it "limits a Free page to 30 links, but not headings", :aggregate_failures do
      create_list(:bio_item, 30, bio_page: page)
      post items, headers: auth_headers_for(admin), as: :json, params: { kind: "link", title: "One too many", url: "https://example.com/x" }
      expect(response).to have_http_status(:payment_required)
      expect(json.dig("error", "details", "feature")).to eq("max_bio_links")

      post items, headers: auth_headers_for(admin), as: :json, params: { kind: "header", title: "A heading" }
      expect(response).to have_http_status(:created)
    end

    it "makes scheduling a Team feature", :aggregate_failures do
      params = { kind: "link", title: "Sale", url: "https://example.com/sale", starts_at: 1.day.from_now.iso8601 }
      post items, headers: auth_headers_for(admin), as: :json, params: params
      expect(response).to have_http_status(:payment_required)
      expect(json.dig("error", "details", "feature")).to eq("bio_scheduling")

      put_on_plan(workspace, "team")
      post items, headers: auth_headers_for(admin), as: :json, params: params
      expect(response).to have_http_status(:created)
    end

    it "doesn't touch another workspace's item", :aggregate_failures do
      foreign = create(:bio_item)

      patch "#{items}/#{foreign.id}", headers: auth_headers_for(admin), as: :json, params: { title: "Hijacked" }

      expect(response).to have_http_status(:not_found)
      expect(foreign.reload.title).not_to eq("Hijacked")
    end

    it "doesn't let a member edit links" do
      post items, headers: auth_headers_for(member), as: :json, params: { kind: "link", title: "Blog", url: "https://example.com/blog" }

      expect(response).to have_http_status(:forbidden)
    end
  end

  describe "analytics" do
    let!(:page) { create(:bio_page, workspace: workspace) }
    let!(:item) { create(:bio_item, bio_page: page, title: "Blog") }

    before do
      BioPageView.insert_all!([
                                { bio_page_id: page.id, workspace_id: workspace.id, viewed_at: 1.day.ago, source: "instagram", country: "US",
                                  device: "mobile", visitor_hash: "a", bot: false },
                                { bio_page_id: page.id, workspace_id: workspace.id, viewed_at: 1.day.ago, source: "instagram", country: "US",
                                  device: "mobile", visitor_hash: "a", bot: false },
                                { bio_page_id: page.id, workspace_id: workspace.id, viewed_at: 2.days.ago, source: "direct", country: "GB",
                                  device: "desktop", visitor_hash: "b", bot: false },
                                { bio_page_id: page.id, workspace_id: workspace.id, viewed_at: 1.day.ago, source: "direct", device: "other",
                                  bot: true, country: nil, visitor_hash: nil },
                                { bio_page_id: page.id, workspace_id: workspace.id, viewed_at: 60.days.ago, source: "direct", device: "other",
                                  bot: false, country: nil, visitor_hash: nil }
                              ])
      link = ShortLink.find_by!(bio_item: item)
      ShortLinkClick.insert_all!([{ short_link_id: link.id, workspace_id: workspace.id, clicked_at: 1.day.ago, network: "bio",
                                    source: "instagram", bot: false },
                                  { short_link_id: link.id, workspace_id: workspace.id, clicked_at: 1.day.ago, network: "bio", source: nil,
                                    bot: true }])
    end

    it "counts people, not robots, and works out the click rate", :aggregate_failures do
      get "#{base}/analytics", headers: auth_headers_for(member), params: { days: 7 }

      expect(response).to have_http_status(:ok)
      data = json["data"]
      expect(data["totals"]).to eq("views" => 3, "visitors" => 2, "clicks" => 1, "click_rate" => 33.3)
      expect(data["sources"].first).to eq("name" => "instagram", "count" => 2)
      expect(data["countries"].pluck("name")).to include("US", "GB")
      expect(data["links"].first).to include("title" => "Blog", "clicks" => 1)
      expect(data["daily"].size).to eq(7)
    end

    it "shows a Free workspace 30 days, and a Team workspace all of it", :aggregate_failures do
      get "#{base}/analytics", headers: auth_headers_for(member), params: { days: 90 }
      expect(json["data"]["days"]).to eq(30)
      expect(json["data"]["totals"]["views"]).to eq(3)

      put_on_plan(workspace, "team")
      get "#{base}/analytics", headers: auth_headers_for(member), params: { days: 90 }
      expect(json["data"]["days"]).to eq(90)
      expect(json["data"]["totals"]["views"]).to eq(4)
    end
  end

  describe "support tools" do
    let(:superadmin) { create(:user, :superadmin) }
    let!(:page) { create(:bio_page, workspace: workspace, handle: "acme") }
    let!(:item) { create(:bio_item, bio_page: page) }

    it "turns a page off with a reason, turning its links off too, and writes it down", :aggregate_failures do
      post "/v1/admin/bio_pages/#{page.id}/disable", headers: auth_headers_for(superadmin), as: :json, params: { reason: "phishing" }

      expect(response).to have_http_status(:ok)
      expect(page.reload).to have_attributes(status: "disabled", disabled_reason: "phishing")
      expect(ShortLink.where(bio_item: item).pluck(:disabled_at)).to all(be_present)
      expect(AdminAuditLog.where(action: "disable_bio_page", resource_id: page.id).count).to eq(1)

      post "/v1/admin/bio_pages/#{page.id}/enable", headers: auth_headers_for(superadmin), as: :json
      expect(page.reload).to be_status_published
      expect(ShortLink.where(bio_item: item).pluck(:disabled_at)).to all(be_nil)
    end

    it "wants a reason", :aggregate_failures do
      post "/v1/admin/bio_pages/#{page.id}/disable", headers: auth_headers_for(superadmin), as: :json, params: { reason: " " }
      expect(response).to have_http_status(:unprocessable_content)
    end

    it "reassigns a handle and writes down who did it" do
      patch "/v1/admin/bio_pages/#{page.id}/handle", headers: auth_headers_for(superadmin), as: :json,
                                                     params: { handle: "acme-official-co", reason: "dispute" }

      expect(page.reload.handle).to eq("acme-official-co")
      expect(AdminAuditLog.find_by(action: "reassign_bio_handle").metadata).to include("from" => "acme", "to" => "acme-official-co")
    end

    it "shows reports to a superadmin only", :aggregate_failures do
      BioPageReport.create!(bio_page: page, reason: "scam")

      get "/v1/admin/bio_pages/reports", headers: auth_headers_for(superadmin)
      expect(json["data"].size).to eq(1)

      get "/v1/admin/bio_pages/reports", headers: auth_headers_for(member_of(workspace, role: :admin))
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe "the page's look" do
    let(:page) { create(:bio_page, workspace: workspace) }

    it "starts a new page in the company's brand once it has one", :aggregate_failures do
      BrandKit.new(workspace).update!(palette: { primary: "#0B3D91" })
      post base, headers: auth_headers_for(admin), as: :json, params: { handle: "brandco" }

      expect(json["data"]["theme"]).to include("preset" => "brand", "button_style" => "solid", "icon_style" => "outline",
                                               "show_logo" => true)
      expect(json["data"]["brand"]).to include("configured" => true)
    end

    it "starts in the default look when the company has no brand yet", :aggregate_failures do
      post base, headers: auth_headers_for(admin), as: :json, params: { handle: "plainco" }

      expect(json["data"]["theme"]).to include("preset" => "light")
      expect(json["data"]["brand"]).to include("configured" => false)
    end

    it "shows the brand as the page would draw it, readable whatever the kit holds", :aggregate_failures do
      BrandKit.new(workspace).update!(palette: { background: "#FFFFFF", text: "#EEEEEE" })
      page
      get base, headers: auth_headers_for(member)

      colors = json["data"]["brand"]["colors"]
      expect(colors["text"]).to eq("#000000")
      expect(colors).to include("bg" => "#FFFFFF")
    end

    it "lets an admin choose icon and button styles, and the logo", :aggregate_failures do
      page
      patch base, headers: auth_headers_for(admin), as: :json,
                  params: { theme: { preset: "brand", icon_style: "brand", button_style: "outline", show_logo: false } }

      expect(response).to have_http_status(:ok)
      expect(json["data"]["theme"]).to include("preset" => "brand", "icon_style" => "brand", "button_style" => "outline",
                                               "show_logo" => false)
    end

    it "refuses a style it does not have", :aggregate_failures do
      page
      patch base, headers: auth_headers_for(admin), as: :json, params: { theme: { icon_style: "glitter" } }
      expect(response).to have_http_status(:unprocessable_content)

      patch base, headers: auth_headers_for(admin), as: :json, params: { theme: { button_style: "neon" } }
      expect(response).to have_http_status(:unprocessable_content)
    end
  end
end
