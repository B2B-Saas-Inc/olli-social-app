require_relative "boot"

require "rails"
require "active_model/railtie"
require "active_job/railtie"
require "active_record/railtie"
require "active_storage/engine"
require "action_controller/railtie"
require "action_mailer/railtie"
require "action_cable/engine"
require "rails/test_unit/railtie"

Bundler.require(*Rails.groups)

module OllieSocialApi
class Application < Rails::Application
config.load_defaults 8.0

# API-only mode  
config.api_only = true

# Timezone  
config.time_zone = "UTC"

# Generators  
config.generators do |g|  
  g.orm :active_record, primary_key_type: :uuid  
  g.test_framework :rspec  
  g.fixture_replacement :factory_bot, dir: "spec/factories"  
end

# Middleware  
config.middleware.use ActionDispatch::Cookies  
config.middleware.use ActionDispatch::Session::CookieStore  
config.middleware.use Rack::Attack

# Active Job queue adapter  
config.active_job.queue_adapter = :solid_queue

# Autoload paths  
config.autoload_paths += %W[  
  #{config.root}/app/services  
  #{config.root}/app/serializers  
  #{config.root}/app/policies  
]

# CORS handled by rack-cors initializer

# Lograge for structured logging  
config.lograge.enabled = true  
config.lograge.formatter = Lograge::Formatters::Json.new  
config.lograge.custom_options = lambda do |event|  
  {  
    user_id: event.payload[:user_id],  
    workspace_id: event.payload[:workspace_id],  
    request_id: event.payload[:request_id]  
  }  
end  
end
end

