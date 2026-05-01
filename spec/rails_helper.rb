# frozen_string_literal: true

ENV["RAILS_ENV"] ||= "test"
require "spec_helper"
require File.expand_path("../config/environment", __dir__)
require "rspec/rails"
require "pundit/matchers"

Dir[Rails.root.join("spec/support/**/*.rb")].sort.each { |f| require f }

# WebMock blocks real HTTP from the test suite and provides stub_request used
# by service specs (Anthropic, Gemini, LinkedIn, etc). disable_net_connect!
# is set with allow_localhost: true so capybara/webdrivers and any local
# API mocks still work.
require "webmock/rspec"
WebMock.disable_net_connect!(allow_localhost: true)

# Rails 8 lazy route loading defers Devise helper method definitions (authenticate_user! etc.)
# Force routes to load now so Devise helpers are available in request specs.
Rails.application.reload_routes!

begin
  ActiveRecord::Migration.maintain_test_schema!
rescue ActiveRecord::PendingMigrationError => e
  abort e.to_s.strip
end

RSpec.configure do |config|
  config.fixture_paths = ["#{Rails.root.join("spec/fixtures")}"]
  config.use_transactional_fixtures = false
  config.infer_spec_type_from_file_location!
  config.filter_rails_from_backtrace!
end
