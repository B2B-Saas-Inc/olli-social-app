# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Module feature flags", type: :request do
  let(:workspace) { create(:workspace) }
  let(:headers) { auth_headers_for(workspace.owner) }
  let(:posthog_flags) { {} }

  before { allow(FeatureFlagService).to receive(:evaluate) { posthog_flags } }

  def call(verb, path)
    public_send(verb, "/v1/workspaces/#{workspace.slug}/#{path}", headers: headers, as: :json)
  end

  def refused_as_disabled?
    response.status == 404 && response.body.include?('"module_disabled"')
  end

  def switch(flag, enabled)
    FeatureFlagOverride.create!(workspace: workspace, flag_name: flag, enabled: enabled)
  end

  id = "00000000-0000-0000-0000-000000000000"

  {
    "analytics" => [[:get, "analytics/posts"], [:get, "analytics/employees"], [:get, "extension_snapshots"]],
    "leaderboard" => [[:get, "leaderboard"]],
    "amplify" => [
      [:get, "amplification_posts"], [:get, "amplification_posts/preview"], [:get, "amplification_posts/#{id}"],
      [:post, "amplification_posts"], [:delete, "amplification_posts/#{id}"],
      [:post, "amplification_posts/#{id}/participants"], [:delete, "amplification_posts/#{id}/participants/#{id}"]
    ],
    "prospecting" => [
      [:get, "pixel_configs"], [:post, "pixel_configs"], [:get, "pixel_configs/#{id}/snippet"],
      [:delete, "pixel_configs/#{id}"], [:get, "visitor_sessions"], [:get, "visitor_sessions/stats"],
      [:get, "visitor_sessions/#{id}"], [:post, "visitor_sessions/#{id}/enrich"]
    ],
    "social_inbox" => [
      [:get, "integrations/linkedin/messaging"], [:get, "integrations/linkedin/messaging/c1/messages"],
      [:post, "integrations/linkedin/messaging/c1/reply"]
    ],
    "incentives" => [
      [:get, "incentive_rewards"], [:post, "incentive_rewards"], [:get, "incentive_rewards/#{id}"],
      [:patch, "incentive_rewards/#{id}"], [:delete, "incentive_rewards/#{id}"],
      [:get, "point_redemptions"], [:post, "point_redemptions"], [:post, "point_redemptions/#{id}/approve"],
      [:post, "point_redemptions/#{id}/reject"], [:post, "point_redemptions/#{id}/fulfill"],
      [:get, "points/balance"]
    ],
    "partnerships" => [
      [:get, "tracked_profiles"], [:post, "tracked_profiles"], [:get, "tracked_profiles/#{id}"],
      [:patch, "tracked_profiles/#{id}"], [:delete, "tracked_profiles/#{id}"]
    ]
  }.each do |flag, endpoints|
    describe "with #{flag} off" do
      endpoints.each do |verb, path|
        it "refuses #{verb.upcase} #{path}" do
          call(verb, path)

          expect(refused_as_disabled?).to be(true), "got #{response.status}: #{response.body.truncate(200)}"
        end
      end
    end

    describe "with #{flag} on" do
      let(:posthog_flags) { { flag => true } }

      it "lets requests through" do
        endpoints.each do |verb, path|
          call(verb, path)

          expect(refused_as_disabled?).to be(false), "#{verb.upcase} #{path} was refused"
        end
      end
    end
  end

  it "follows a workspace override that switches a module off" do
    posthog_flags["leaderboard"] = true
    switch("leaderboard", false)

    call(:get, "leaderboard")

    expect(refused_as_disabled?).to be(true)
  end

  it "follows a workspace override that switches a module on" do
    switch("leaderboard", true)

    call(:get, "leaderboard")

    expect(response).to have_http_status(:ok)
  end

  it "keeps the analytics summary the dashboard reads open while analytics is off" do
    call(:get, "analytics")

    expect(response).to have_http_status(:ok)
  end
end
