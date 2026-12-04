# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Plan features", type: :request do
  let(:user) { create(:user) }
  let(:workspace) { create(:workspace, owner: user) }

  it "returns every module flag the web app gates a route on" do
    allow(FeatureFlagService).to receive(:flags_for).and_return("partnerships" => true, "unrelated" => true)

    get "/v1/workspaces/#{workspace.slug}/plan_features", headers: auth_headers_for(user)

    flags = response.parsed_body.dig("data", "module_flags") || response.parsed_body["module_flags"]
    expect(flags).to eq("partnerships" => true)
  end
end
