# frozen_string_literal: true

require "rails_helper"

# What the middleware refuses and what it hands on. spec/requests/null_byte_params_spec.rb
# covers the endpoints behind it.
RSpec.describe RejectNullBytes do
  let(:app) { ->(env) { [200, {}, [ActionDispatch::Request.new(env).request_parameters.to_json]] } }

  def status(path = "/v1/anything", params: {}, body: params.to_json, content_type: "application/json")
    env = Rack::MockRequest.env_for(path, method: "POST", input: body, "CONTENT_TYPE" => content_type)
    described_class.new(app).call(env).first
  end

  # A 400 here would change what a failed sign-in says; User answers for these.
  %w[password password_confirmation current_password].each do |name|
    it "leaves a null byte in user[#{name}] to User" do
      expect(status(params: { user: { name => "a\u0000b" } })).to eq(200)
    end

    it "refuses one in #{name} anywhere else" do
      expect(status(params: { name => "a\u0000b" })).to eq(400)
    end

    it "refuses one in user[#{name}] when that is not a string" do
      expect(status(params: { user: { name => ["a\u0000b"] } })).to eq(400)
    end
  end

  it "still refuses one beside a password" do
    expect(status(params: { user: { email: "a\u0000b", password: "a\u0000b" } })).to eq(400)
  end

  it "refuses one in a parameter's name" do
    expect(status(params: { "a\u0000b" => 1 })).to eq(400)
  end

  it "leaves a body it cannot parse for Rails to refuse" do
    app = ->(_env) { [200, {}, []] }
    env = Rack::MockRequest.env_for("/v1/anything", method: "POST", input: "{", "CONTENT_TYPE" => "application/json")

    expect(described_class.new(app).call(env).first).to eq(200)
  end

  it "leaves the body readable" do
    body = '{"user":{"email":"ada@example.com"}}'
    env = Rack::MockRequest.env_for("/v1/anything", method: "POST", input: body, "CONTENT_TYPE" => "application/json")
    reader = ->(inner) { [200, {}, [ActionDispatch::Request.new(inner).body.read]] }

    expect(described_class.new(reader).call(env).last).to eq([body])
  end

  [
    "/ingest/e/", "/ingest//e/", "/rails/active_storage/disk/token",
    "/v1/webhooks/stripe", "/v1/webhooks/enrichment.json", "/v1/integrations/slack/events",
    "/v1/integrations/slack/commands/", "/v1//integrations/slack/interactive"
  ].each do |path|
    it "does not read #{path}" do
      expect(status(path, params: { text: "a\u0000b" })).to eq(200)
    end
  end

  [
    "/v1/ingest/e/", "/ingestion", "/v1/webhooks/stripey", "/v1/webhooks/other",
    "/v1/integrations/slack/callback", "/v1/profile/v1/webhooks/stripe", "/rails/active_storage/direct_uploads"
  ].each do |path|
    it "reads #{path}" do
      expect(status(path, params: { text: "a\u0000b" })).to eq(400)
    end
  end
end
