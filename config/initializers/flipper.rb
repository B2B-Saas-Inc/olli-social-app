require "flipper"
require "flipper/adapters/active_record"

# The Flipper Engine auto-configures Cloud when FLIPPER_CLOUD_TOKEN is present.
# In non-production environments, override that and use the local ActiveRecord adapter.
unless Rails.env.production?
  Flipper.configure do |config|
    config.default { Flipper.new(Flipper::Adapters::ActiveRecord.new) }
  end
end
