# Solid Queue configuration
# See config/queue.yml for queue-specific settings
Rails.application.configure do
  config.solid_queue.logger = Rails.logger
  config.solid_queue.on_thread_error = lambda { |exception|
    Rails.error.report(exception, handled: false, source: "solid_queue")
  }
end
