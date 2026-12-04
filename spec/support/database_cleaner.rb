# frozen_string_literal: true

RSpec.configure do |config|
  config.before(:suite) do
    DatabaseCleaner.strategy = :transaction
    DatabaseCleaner.clean_with(:truncation)
  end

  config.around do |example|
    # Specs that use more than one connection ask for :truncation.
    DatabaseCleaner.strategy = example.metadata[:truncation] ? :truncation : :transaction
    DatabaseCleaner.cleaning do
      example.run
    end
  end
end
