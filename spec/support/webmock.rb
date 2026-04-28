# frozen_string_literal: true

require "webmock/rspec"

# Disable all real HTTP connections in tests.
# Any spec that needs to call an external API must stub it with webmock.
WebMock.disable_net_connect!(
  allow_localhost: true,
  allow: [
    "127.0.0.1",
    "chromedriver.storage.googleapis.com"  # for system tests if added later
  ]
)
