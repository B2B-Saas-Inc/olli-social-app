# frozen_string_literal: true

require "rails_helper"

RSpec.describe "A workspace's company page" do
  include ActiveJob::TestHelper

  let(:workspace) { create(:workspace) }
  let(:admin) { member_of(workspace, role: :admin) }
  let(:member) { member_of(workspace) }
  let(:base) { "/v1/workspaces/#{workspace.slug}" }
  let(:linkedin) do
    create(:integration, workspace: workspace, user: admin, platform: "linkedin", platform_settings: {})
  end
  let!(:profile) { account("Admin profile", account_type: "personal") }
  let!(:brand) { account("Brand") }
  let!(:other) { account("Other brand") }

  def account(name, account_type: "organization", integration: linkedin, **attributes)
    create(:social_account, workspace: workspace, user: integration.user, integration: integration,
                            platform: integration.platform, account_type: account_type, name: name, **attributes)
  end

  def listed(as: admin, **params)
    get "#{base}/social_accounts", params: params, headers: auth_headers_for(as)
    expect(response).to have_http_status(:ok)
    response.parsed_body
  end

  def names(body)
    body["data"].pluck("name")
  end

  def choose(page, as: admin, platform: "linkedin")
    put "#{base}/social_accounts/company_page", params: { platform: platform, social_account_id: page&.id },
                                                headers: auth_headers_for(as)
  end

  def post_to(account, as: admin)
    post "#{base}/social_posts",
         params: { social_account_ids: [account.id], content: "Hello", scheduled_for: 1.day.from_now.iso8601 },
         headers: auth_headers_for(as)
  end

  describe "before a page is chosen" do
    it "offers only personal accounts when several pages are connected, and asks for a choice" do
      body = listed

      expect(names(body)).to eq(["Admin profile"])
      expect(body.dig("meta", "company_pages_needed")).to eq(["linkedin"])
    end

    it "sends each network's text limit, which Compose shows as the text changes" do
      expect(listed.dig("meta", "text_limits")).to include("linkedin" => 3000, "twitter" => 280, "bluesky" => 300)
    end

    it "uses the only page there is" do
      other.update!(status: :inactive)

      body = listed

      expect(names(body)).to contain_exactly("Admin profile", "Brand")
      expect(body.dig("meta", "company_pages_needed")).to eq([])
    end

    it "uses the page already picked for LinkedIn analytics" do
      linkedin.update!(platform_settings: { "selected_organization_id" => other.external_id })

      expect(names(listed)).to contain_exactly("Admin profile", "Other brand")
    end
  end

  describe "choosing" do
    it "offers the chosen page and personal accounts, and lists every page for Settings" do
      choose(brand)

      expect(response).to have_http_status(:ok)
      expect(names(listed)).to contain_exactly("Admin profile", "Brand")
      everything = listed(include_all: true)["data"]
      expect(everything.to_h { |a| [a["name"], a["destination"]] })
        .to eq("Admin profile" => true, "Brand" => true, "Other brand" => false)
    end

    it "keeps one page per network" do
      x = create(:integration, workspace: workspace, user: admin, platform: "twitter")
      handle = account("Brand on X", integration: x)
      account("Second handle", integration: x)

      choose(brand)
      choose(handle, platform: "twitter")

      expect(names(listed)).to contain_exactly("Admin profile", "Brand", "Brand on X")
    end

    it "can leave a network without a company page" do
      other.update!(status: :inactive)

      choose(nil)

      body = listed
      expect(names(body)).to eq(["Admin profile"])
      expect(body.dig("meta", "company_pages_needed")).to eq([])
    end

    it "does not move to another page when the chosen one is disconnected" do
      choose(brand)
      brand.update!(status: :inactive)

      body = listed

      expect(names(body)).to eq(["Admin profile"])
      expect(body.dig("meta", "company_pages_needed")).to eq(["linkedin"])
    end

    it "makes LinkedIn analytics follow the same page, on that connection only" do
      teammate = create(:integration, workspace: workspace, user: member, platform: "linkedin",
                                      platform_settings: { "selected_organization_id" => "old", "display_name" => "T" })

      choose(brand)

      expect(linkedin.reload.platform_settings).to include("selected_organization_id" => brand.external_id,
                                                           "selected_organization_name" => "Brand")
      expect(teammate.reload.platform_settings).to eq("display_name" => "T")
    end

    it "stops LinkedIn analytics and the post sync reading the old page when no page is chosen" do
      teammate = create(:integration, workspace: workspace, user: member, platform: "linkedin",
                                      platform_settings: { "selected_organization_id" => "old", "display_name" => "T" })
      choose(brand)

      choose(nil)

      expect(response).to have_http_status(:ok)
      expect(linkedin.reload.platform_settings).not_to include("selected_organization_id", "selected_organization_name")
      expect(teammate.reload.platform_settings).to eq("display_name" => "T")
    end

    it "keeps the workspace's other settings" do
      workspace.update!(settings: { "brand_voice" => "Plain" })

      choose(brand)

      expect(workspace.reload.settings).to include("brand_voice" => "Plain",
                                                   "company_pages" => { "linkedin" => brand.external_id })
    end

    it "is for workspace admins" do
      choose(brand, as: member)

      expect(response).to have_http_status(:forbidden)
      expect(workspace.reload.settings).not_to have_key("company_pages")
    end

    it "refuses a personal account or another workspace's page" do
      choose(profile)
      expect(response).to have_http_status(:not_found)

      foreign = create(:social_account, account_type: "organization")
      choose(foreign)
      expect(response).to have_http_status(:not_found)
    end

    it "follows the page picked through the older LinkedIn endpoint" do
      choose(brand)

      patch "#{base}/integrations/linkedin/select_organization",
            params: { organization_id: other.external_id, organization_name: "Other brand" },
            headers: auth_headers_for(admin)

      expect(names(listed)).to contain_exactly("Admin profile", "Other brand")
    end
  end

  describe "new posts" do
    before { choose(brand) }

    it "go to the chosen page" do
      expect { post_to(brand) }.to change(CalendarEvent, :count).by(1)
    end

    it "are refused for another page, naming it and where to change that" do
      expect { post_to(other) }.not_to change(CalendarEvent, :count)

      expect(response.body).to include("Other brand is not this workspace's company page")
    end

    it "cannot be made on the calendar for another page" do
      params = { calendar_event: { title: "T", content: "Hello", social_account_id: other.id,
                                   scheduled_for: 1.day.from_now.iso8601 } }

      expect { post "#{base}/calendar_events", params: params, headers: auth_headers_for(admin) }
        .not_to change(CalendarEvent, :count)
      expect(response.body).to include("not this workspace's company page")
    end

    it "still apply to a member's own page only when it is the chosen one" do
      own = create(:integration, workspace: workspace, user: member, platform: "linkedin")
      theirs = account("Member's side page", integration: own)

      expect(names(listed(as: member))).to eq([])
      expect { post_to(theirs, as: member) }.not_to change(CalendarEvent, :count)
    end
  end

  describe "posts already scheduled" do
    let!(:event) do
      choose(other)
      create(:calendar_event, workspace: workspace, user: admin, social_account: other, content: "Hello",
                              status: :scheduled, scheduled_for: 2.days.from_now)
    end

    before { choose(brand) }

    it "can still be edited and keep their page" do
      patch "#{base}/calendar_events/#{event.id}", params: { calendar_event: { content: "Edited" } },
                                                   headers: auth_headers_for(admin)

      expect(response).to have_http_status(:ok)
      expect(event.reload).to have_attributes(content: "Edited", social_account_id: other.id)
    end

    it "cannot be moved to a page that is not chosen" do
      patch "#{base}/calendar_events/#{event.id}", params: { calendar_event: { social_account_id: brand.id } },
                                                   headers: auth_headers_for(admin)
      expect(response).to have_http_status(:ok)

      patch "#{base}/calendar_events/#{event.id}", params: { calendar_event: { social_account_id: other.id } },
                                                   headers: auth_headers_for(admin)
      expect(response.body).to include("not this workspace's company page")
    end
  end
end
