# frozen_string_literal: true

require "rails_helper"

RSpec.describe "PATCH /v1/admin/ai_config model check", type: :request do
  let(:admin) { create(:user, :superadmin) }
  let(:store) { ActiveSupport::Cache::MemoryStore.new }

  around do |example|
    previous = ENV.fetch("ANTHROPIC_API_KEY", nil)
    ENV["ANTHROPIC_API_KEY"] = "sk-ant-test"
    example.run
  ensure
    ENV["ANTHROPIC_API_KEY"] = previous
  end

  before { allow(Rails).to receive(:cache).and_return(store) }

  def patch_config(params)
    patch "/v1/admin/ai_config", params: params, headers: auth_headers_for(admin)
  end

  it "saves a catalog model without asking the provider" do
    patch_config(primary_provider: "anthropic", primary_model: "claude-sonnet-5-6")

    expect(response).to have_http_status(:ok)
    expect(store.read("ai_config:primary_model")).to eq("claude-sonnet-5-6")
    expect(a_request(:any, /anthropic\.com/)).not_to have_been_made
  end

  it "saves a new model the provider serves" do
    stub_request(:get, "https://api.anthropic.com/v1/models/claude-sonnet-9-1").to_return(status: 200, body: "{}")

    patch_config(primary_provider: "anthropic", primary_model: "claude-sonnet-9-1")

    expect(response).to have_http_status(:ok)
    expect(store.read("ai_config:primary_model")).to eq("claude-sonnet-9-1")
  end

  it "refuses a model the provider does not serve with a 422 and saves nothing" do
    stub_request(:get, "https://api.anthropic.com/v1/models/claude-sonnet-9-9").to_return(status: 404, body: "{}")

    patch_config(primary_provider: "anthropic", primary_model: "claude-sonnet-9-9")

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body["message"]).to include("claude-sonnet-9-9")
    expect(store.read("ai_config:primary_model")).to be_nil
  end

  it "returns 503 and saves nothing when the provider cannot be reached" do
    stub_request(:get, "https://api.anthropic.com/v1/models/claude-sonnet-9-1").to_timeout

    patch_config(primary_provider: "anthropic", primary_model: "claude-sonnet-9-1")

    expect(response).to have_http_status(:service_unavailable)
    expect(store.read("ai_config:primary_model")).to be_nil
  end

  it "refuses an id that is not a model id for the provider without a request" do
    patch_config(primary_provider: "anthropic", primary_model: "gpt-6-luna")

    expect(response).to have_http_status(:unprocessable_content)
    expect(a_request(:any, /.*/)).not_to have_been_made
  end

  it "does not ask the provider again for a model that is already saved" do
    store.write("ai_config:fallback_model", "claude-sonnet-9-1")

    patch_config(fallback_provider: "anthropic", fallback_model: "claude-sonnet-9-1")

    expect(response).to have_http_status(:ok)
    expect(a_request(:any, /.*/)).not_to have_been_made
  end
end
