# frozen_string_literal: true

# PostHog's flag endpoint answers "no flags" unless a spec stubs it itself:
# code that reads a flag in passing (the avatar checks whether Olli's agents
# are on before choosing its tools) then sees every flag off, as it would with
# PostHog unreachable. A spec's own stub_request is registered later and wins.
RSpec.configure do |config|
  config.before do
    stub_request(:post, %r{\Ahttps://[^/]+/flags\?v=2\z})
      .to_return(status: 200, body: { flags: {} }.to_json, headers: { "Content-Type" => "application/json" })
  end
end
