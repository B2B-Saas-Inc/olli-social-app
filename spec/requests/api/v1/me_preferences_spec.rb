# frozen_string_literal: true

require "rails_helper"

# Interface preferences are kept per person and per workspace (spec 4.2, 4.3,
# 11.9), so the sidebar and side columns look the same on every device.
RSpec.describe "My interface preferences", type: :request do
  let(:workspace) { create(:workspace) }
  let(:member) { member_of(workspace) }
  let(:path) { "/v1/workspaces/#{workspace.slug}/me/preferences" }

  def attributes
    response.parsed_body.dig("data", "attributes")
  end

  it "starts with the sidebar open and every side column shown" do
    get path, headers: auth_headers_for(member)

    expect(response).to have_http_status(:ok)
    expect(attributes).to eq("sidebar_collapsed" => false, "side_column_hidden" => {},
                             "calendar_week" => { "weekdays_only" => false, "start_hour" => nil, "end_hour" => nil },
                             "underline_cliches" => true)
  end

  it "saves a change and reads it back, as another device would" do
    patch path, params: { preferences: { sidebar_collapsed: true, side_column_hidden: { feed: true } } },
                headers: auth_headers_for(member), as: :json
    expect(response).to have_http_status(:ok)

    get path, headers: auth_headers_for(member)
    expect(attributes).to eq("sidebar_collapsed" => true, "side_column_hidden" => { "feed" => true },
                             "calendar_week" => { "weekdays_only" => false, "start_hour" => nil, "end_hour" => nil },
                             "underline_cliches" => true)
  end

  it "changes only the keys it is sent" do
    patch path, params: { side_column_hidden: { feed: true } }, headers: auth_headers_for(member), as: :json
    patch path, params: { side_column_hidden: { compose: true } }, headers: auth_headers_for(member), as: :json
    patch path, params: { sidebar_collapsed: true }, headers: auth_headers_for(member), as: :json

    expect(attributes).to eq("sidebar_collapsed" => true, "side_column_hidden" => { "feed" => true, "compose" => true },
                             "calendar_week" => { "weekdays_only" => false, "start_hour" => nil, "end_hour" => nil },
                             "underline_cliches" => true)
  end

  it "ignores pages that have no side column" do
    patch path, params: { side_column_hidden: { billing: true, goals: true } }, headers: auth_headers_for(member), as: :json

    expect(attributes["side_column_hidden"]).to eq("goals" => true)
  end

  it "underlines clichés until the person turns it off, and leaves the choice alone after that" do
    patch path, params: { preferences: { underline_cliches: false } }, headers: auth_headers_for(member), as: :json
    expect(attributes["underline_cliches"]).to be(false)

    patch path, params: { preferences: { sidebar_collapsed: true } }, headers: auth_headers_for(member), as: :json
    expect(attributes).to include("underline_cliches" => false, "sidebar_collapsed" => true)

    patch path, params: { preferences: { underline_cliches: true } }, headers: auth_headers_for(member), as: :json
    expect(attributes["underline_cliches"]).to be(true)
  end

  it "keeps one person's choice from another's" do
    other = member_of(workspace)
    patch path, params: { sidebar_collapsed: true }, headers: auth_headers_for(member), as: :json

    get path, headers: auth_headers_for(other)
    expect(attributes["sidebar_collapsed"]).to be(false)
  end

  it "keeps a choice to one workspace" do
    elsewhere = create(:workspace)
    create(:workspace_membership, user: member, workspace: elsewhere, role: :member, status: :active)
    patch path, params: { sidebar_collapsed: true }, headers: auth_headers_for(member), as: :json

    get "/v1/workspaces/#{elsewhere.slug}/me/preferences", headers: auth_headers_for(member)
    expect(attributes["sidebar_collapsed"]).to be(false)
  end

  it "refuses someone outside the workspace" do
    get path, headers: auth_headers_for(create(:user))

    expect(response.status).to be_in([403, 404])
  end

  describe "the calendar week view" do
    def save(week)
      patch path, params: { preferences: { calendar_week: week } }, headers: auth_headers_for(member), as: :json
    end

    it "saves weekdays only and a range of hours, and reads them back" do
      save(weekdays_only: true, start_hour: 8, end_hour: 18)
      expect(response).to have_http_status(:ok)
      expect(attributes["calendar_week"]).to eq("weekdays_only" => true, "start_hour" => 8, "end_hour" => 18)

      get path, headers: auth_headers_for(member)
      expect(attributes["calendar_week"]).to eq("weekdays_only" => true, "start_hour" => 8, "end_hour" => 18)
    end

    it "changes only the keys it is sent" do
      save(start_hour: 7, end_hour: 20)
      save(weekdays_only: true)
      expect(attributes["calendar_week"]).to eq("weekdays_only" => true, "start_hour" => 7, "end_hour" => 20)

      save(end_hour: 22)
      expect(attributes["calendar_week"]).to eq("weekdays_only" => true, "start_hour" => 7, "end_hour" => 22)
    end

    it "goes back to the automatic range with nulls" do
      save(start_hour: 7, end_hour: 20)
      save(start_hour: nil, end_hour: nil)

      expect(response).to have_http_status(:ok)
      expect(attributes["calendar_week"]).to eq("weekdays_only" => false, "start_hour" => nil, "end_hour" => nil)
    end

    it "keeps the sidebar settings it is not sent" do
      patch path, params: { sidebar_collapsed: true }, headers: auth_headers_for(member), as: :json
      save(weekdays_only: true)

      expect(attributes).to include("sidebar_collapsed" => true)
    end

    it "accepts the whole day, 0 to 24" do
      save(start_hour: 0, end_hour: 24)

      expect(response).to have_http_status(:ok)
      expect(attributes["calendar_week"]).to include("start_hour" => 0, "end_hour" => 24)
    end

    [
      [{ start_hour: 18, end_hour: 8 }, "earlier than"],
      [{ start_hour: 9, end_hour: 9 }, "earlier than"],
      [{ start_hour: 24 }, "start_hour must be"],
      [{ start_hour: -1 }, "start_hour must be"],
      [{ end_hour: 0 }, "end_hour must be"],
      [{ end_hour: 25 }, "end_hour must be"],
      [{ end_hour: 9.5 }, "end_hour must be"],
      [{ start_hour: "soon" }, "start_hour must be"],
      [{ weekdays_only: "maybe" }, "weekdays_only must be"]
    ].each do |week, message|
      it "refuses #{week.inspect} and changes nothing" do
        save(start_hour: 6, end_hour: 12)
        save(week)

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.parsed_body.dig("error", "message")).to include(message)
        get path, headers: auth_headers_for(member)
        expect(attributes["calendar_week"]).to eq("weekdays_only" => false, "start_hour" => 6, "end_hour" => 12)
      end
    end

    it "checks a new start hour against the end hour already saved" do
      save(start_hour: 6, end_hour: 12)
      save(start_hour: 14)

      expect(response).to have_http_status(:unprocessable_content)
    end
  end
end
