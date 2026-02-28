max_threads_count = ENV.fetch("RAILS_MAX_THREADS", 5)
min_threads_count = ENV.fetch("RAILS_MIN_THREADS") { max_threads_count }
threads min_threads_count, max_threads_count

worker_timeout 3600 if ENV.fetch("RAILS_ENV", "development") == "development"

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

