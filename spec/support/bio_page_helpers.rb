# frozen_string_literal: true

# :bio_pages turns Link in bio on with olli.social as the page domain. Caches that
# outlive a request are emptied around every example.
RSpec.configure do |config|
  config.before do
    BioPages::Hosts.reset!
    PublicBioPagesController.forget_all
  end

  config.around(:each, :bio_pages) do |example|
    previous = ENV.fetch("BIO_PAGE_DOMAIN", nil)
    ENV["BIO_PAGE_DOMAIN"] = "olli.social"
    example.run
  ensure
    ENV["BIO_PAGE_DOMAIN"] = previous
  end
end
