# frozen_string_literal: true

# SimpleCov must be started before any application code is loaded
require "simplecov"

SimpleCov.start "rails" do
  # Track all app code
  add_filter "/spec/"
  add_filter "/config/"
  add_filter "/db/"
  add_filter "/vendor/"

  add_group "Controllers", "app/controllers"
  add_group "Models", "app/models"
  add_group "Services", "app/services"
  add_group "Policies", "app/policies"
  add_group "Serializers", "app/serializers"
  add_group "Jobs", "app/jobs"
  add_group "Mailers", "app/mailers"

  # Coverage report formats: HTML for local dev, JSON for CI
  if ENV["CI"]
    require "simplecov_json_formatter"
    formatter SimpleCov::Formatter::MultiFormatter.new([
      SimpleCov::Formatter::HTMLFormatter,
      SimpleCov::Formatter::JSONFormatter
    ])
  else
    formatter SimpleCov::Formatter::HTMLFormatter
  end

  # Minimum coverage threshold — CI will fail if below 80%
  minimum_coverage 80
  minimum_coverage_by_file 50

  # Merge results from parallel test runs if applicable
  enable_coverage :branch
end

RSpec.configure do |config|
  config.expect_with :rspec do |expectations|
    expectations.include_chain_clauses_in_custom_matcher_descriptions = true
  end

  config.mock_with :rspec do |mocks|
    mocks.verify_partial_doubles = true
  end

  config.shared_context_metadata_behavior = :apply_to_host_groups

  config.filter_run_when_matching :focus

  config.example_status_persistence_file_path = "spec/examples.txt"

  config.disable_monkey_patching!

  if config.files_to_run.one?
    config.default_formatter = "doc"
  end

  config.profile_examples = 10

  config.order = :random

  Kernel.srand config.seed
end
