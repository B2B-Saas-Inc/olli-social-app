# frozen_string_literal: true

class ApplicationJob < ActiveJob::Base

# Automatically retry jobs that encounter a deadlock
retry_on ActiveRecord::Deadlocked

# Most jobs are safe to ignore if the underlying records are no longer available
discard_on ActiveJob::DeserializationError

# Default queue
queue_as :default
end

