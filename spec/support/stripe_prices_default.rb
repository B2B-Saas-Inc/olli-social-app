# frozen_string_literal: true

# Stripe answers "no such price" unless a spec stubs the price itself: pages
# that show a plan's seat price read it from Stripe in passing, and then show
# none, as they would with Stripe unreachable. A spec's own stub_request is
# registered later and wins.
RSpec.configure do |config|
  config.before do
    stub_request(:get, %r{\Ahttps://api\.stripe\.com/v1/prices/[^/?]+(\?.*)?\z})
      .to_return(status: 404, headers: { "Content-Type" => "application/json" },
                 body: { error: { type: "invalid_request_error", code: "resource_missing",
                                  message: "No such price" } }.to_json)
  end
end
