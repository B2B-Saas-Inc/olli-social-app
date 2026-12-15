# frozen_string_literal: true

# :short_links turns shortening on with olli.link as Olli's domain. Caches that
# outlive a request are emptied around every example.
RSpec.configure do |config|
  config.before do
    ShortLinks::Hosts.reset!
    ShortLinkRedirectsController.forget_all
  end

  config.around(:each, :short_links) do |example|
    previous = ENV.fetch("SHORT_LINK_DOMAIN", nil)
    ENV["SHORT_LINK_DOMAIN"] = "olli.link"
    example.run
  ensure
    ENV["SHORT_LINK_DOMAIN"] = previous
  end
end
