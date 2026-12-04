# frozen_string_literal: true

require "rails_helper"
require "open3"

# Added in dc00a45, 27c013f, 72734db and 030a273, lost in merge 2bc17b1.
RSpec.describe "Response and log hardening", type: :request do
  it "sends the security headers" do
    get "/up"

    expect(response.headers.to_h).to include(
      "x-frame-options" => "DENY",
      "x-content-type-options" => "nosniff",
      "referrer-policy" => "strict-origin-when-cross-origin",
      "x-download-options" => "noopen",
      "x-permitted-cross-domain-policies" => "none",
      "permissions-policy" => "camera=(), microphone=(), geolocation=(), payment=()"
    )
  end

  it "asks crawlers to stay away from the API" do
    get "/robots.txt"

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("User-agent: *", "Disallow: /v1/")
  end

  it "filters credentials and card fields from logged parameters" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    keys = %w[authorization credit_card card_number cvv cvc webhook_secret signing_secret]

    expect(filter.filter(keys.index_with("value")).values.uniq).to eq(["[FILTERED]"])
  end

  {
    "debug" => "info",
    "warn" => "warn",
    "nonsense" => "info"
  }.each do |requested, used|
    it "logs at #{used} in production when RAILS_LOG_LEVEL is #{requested}" do
      output, status = Open3.capture2e(
        { "RAILS_ENV" => "production", "RAILS_LOG_LEVEL" => requested, "ENCRYPTION_KEY" => "k" * 32 },
        "bin/rails", "runner", "puts 'level=' + Rails.application.config.log_level.to_s", chdir: Rails.root.to_s
      )

      expect(status).to be_success, output
      expect(output).to include("level=#{used}\n")
    end
  end
end
