# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Notification preferences", type: :request do
  let(:user) { create(:user) }
  let(:workspace) { create(:workspace, owner: user) }
  let(:path) { "/v1/workspaces/#{workspace.id}/notification_preferences" }
  let(:defaults) { NotificationPreference::DEFAULT_PREFERENCES }

  def saved
    NotificationPreference.find_by!(user: user, workspace: workspace).preferences
  end

  describe "GET" do
    it "returns the saved settings, the defaults and the valid keys" do
      get path, headers: auth_headers_for(user)

      expect(response).to have_http_status(:ok)
      attributes = response.parsed_body.dig("data", "attributes")
      expect(attributes["preferences"]).to eq(defaults)
      expect(attributes["defaults"]).to eq(defaults)
      expect(attributes["valid_categories"]).to eq(%w[amplification campaign support calendar system])
      expect(attributes["valid_channels"]).to eq(%w[in_app slack email])
    end
  end

  describe "PATCH" do
    NotificationPreference::VALID_CATEGORIES.each do |category|
      NotificationPreference::VALID_CHANNELS.each do |channel|
        it "saves #{category} #{channel} switched to the opposite of its default" do
          flipped = !NotificationPreference::DEFAULT_PREFERENCES.dig(category, channel)

          patch path, params: { preferences: { category => { channel => flipped } } },
                      headers: auth_headers_for(user), as: :json

          expect(response).to have_http_status(:ok)
          expect(response.parsed_body.dig("data", "attributes", "preferences", category, channel)).to eq(flipped)
          expect(saved.dig(category, channel)).to eq(flipped)
        end
      end
    end

    it "saves the calendar reminder email switch the settings page sends" do
      page_body = defaults.deep_merge("calendar" => { "email" => true })

      patch path, params: { preferences: page_body }, headers: auth_headers_for(user), as: :json

      expect(response).to have_http_status(:ok)
      expect(saved).to eq(page_body)
    end

    it "changes only the categories and channels it names" do
      patch path, params: { preferences: { system: { email: true } } }, headers: auth_headers_for(user), as: :json
      patch path, params: { preferences: { calendar: { slack: false } } }, headers: auth_headers_for(user), as: :json

      expect(saved).to eq(defaults.deep_merge("system" => { "email" => true }, "calendar" => { "slack" => false }))
    end

    it "drops unknown categories and channels instead of failing the save" do
      patch path, params: { preferences: { calendar: { email: true, pager: true }, billing: { email: true } } },
                  headers: auth_headers_for(user), as: :json

      expect(response).to have_http_status(:ok)
      expect(saved.keys).to match_array(NotificationPreference::VALID_CATEGORIES)
      expect(saved["calendar"]).to eq("in_app" => true, "slack" => true, "email" => true)
    end

    it "saves even when the stored row holds a category that is no longer valid" do
      pref = NotificationPreference.for(user, workspace)
      pref.update_column(:preferences, defaults.merge("mentions" => { "email" => true }))

      patch path, params: { preferences: { calendar: { email: true } } }, headers: auth_headers_for(user), as: :json

      expect(response).to have_http_status(:ok)
      expect(saved).not_to have_key("mentions")
      expect(saved.dig("calendar", "email")).to be(true)
    end

    it "casts string values to booleans" do
      patch path, params: { preferences: { campaign: { email: "false" } } }, headers: auth_headers_for(user), as: :json

      expect(saved.dig("campaign", "email")).to be(false)
    end

    it "returns 400 when the body has no preferences" do
      patch path, params: { other: {} }, headers: auth_headers_for(user), as: :json

      expect(response).to have_http_status(:bad_request)
    end

    it "keeps each person's settings to themselves" do
      teammate = create(:user)
      create(:workspace_membership, user: teammate, workspace: workspace, role: :member, status: :active)

      patch path, params: { preferences: { calendar: { email: true } } }, headers: auth_headers_for(teammate), as: :json

      expect(NotificationPreference.find_by!(user: teammate, workspace: workspace).preferences.dig("calendar", "email")).to be(true)
      expect(NotificationPreference.find_by(user: user, workspace: workspace)).to be_nil
    end

    it "refuses someone outside the workspace" do
      patch path, params: { preferences: { calendar: { email: true } } }, headers: auth_headers_for(create(:user)), as: :json

      expect(response).to have_http_status(:forbidden).or have_http_status(:not_found)
      expect(NotificationPreference.count).to eq(0)
    end
  end

  describe "PUT from a web page loaded before this fix" do
    it "accepts the map under notification_preferences" do
      put path, params: { notification_preferences: { calendar: { email: true } } },
                headers: auth_headers_for(user), as: :json

      expect(response).to have_http_status(:ok)
      expect(saved.dig("calendar", "email")).to be(true)
    end
  end
end
