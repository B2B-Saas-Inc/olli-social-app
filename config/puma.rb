# frozen_string_literal: true

max_threads_count = ENV.fetch("RAILS_MAX_THREADS", 5)
min_threads_count = ENV.fetch("RAILS_MIN_THREADS") { max_threads_count }
threads min_threads_count, max_threads_count

if ENV.fetch("RAILS_ENV", "development") == "development"
  worker_timeout 3600
else
  # SolidQueue jobs run in Puma worker threads (SOLID_QUEUE_IN_PUMA=true).
  # LinkedIn sync processes 100+ posts with API calls — needs headroom beyond
  # the default 60s or Puma kills workers mid-job.
  worker_timeout 300
end

port ENV.fetch("PORT", 3000)

environment ENV.fetch("RAILS_ENV", "development")

pidfile ENV.fetch("PIDFILE", "tmp/pids/server.pid")

if ENV["RAILS_ENV"] == "production"
workers ENV.fetch("WEB_CONCURRENCY", 2)
preload_app!
end

# Run Solid Queue in Puma if configured
if ENV["SOLID_QUEUE_IN_PUMA"]
plugin :solid_queue
end

plugin :tmp_restart

