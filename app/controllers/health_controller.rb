# frozen_string_literal: true

# Unified health check controller for the olli API.
#
# GET /health -- Full health check (database, cache, queue).
#                Returns 200 if all systems are operational, 503 if any
#                check fails. Intended for load balancers and monitoring.
#
# Addresses LOW-7 from the adversarial audit by adding meaningful
# Solid Queue health verification beyond a simple job count.
class HealthController < ApplicationController
  skip_before_action :authenticate_user!

  # Maximum age (in seconds) of the most recent Solid Queue process
  # heartbeat before the queue is considered stale. Solid Queue workers
  # send heartbeats every ~30 seconds, so 5 minutes of silence
  # indicates a likely worker crash or freeze.
  QUEUE_HEARTBEAT_STALENESS_THRESHOLD = 5.minutes

  # Maximum time a job may remain in the "claimed" state before it is
  # flagged as stuck. Jobs that exceed this threshold suggest a worker
  # died mid-execution without releasing the claim.
  STUCK_JOB_THRESHOLD = 5.minutes

  # GET /health
  def show
    checks = {
      database: check_database,
      cache: check_cache,
      queue: check_queue
    }

    all_ok = checks.values.all? { |c| c[:status] == "ok" }
    status = all_ok ? :ok : :service_unavailable

    render json: {
      status: all_ok ? "ok" : "degraded",
      timestamp: Time.current.iso8601,
      version: ENV.fetch("APP_VERSION", "unknown"),
      checks: checks
    }, status: status
  end

  private

  # Verify the primary database is reachable with a trivial query.
  def check_database
    ActiveRecord::Base.connection.execute("SELECT 1")
    { status: "ok" }
  rescue StandardError => e
    { status: "error", message: e.message }
  end

  # Verify the cache backend can round-trip a write and read.
  def check_cache
    test_key = "health_check_#{SecureRandom.hex(4)}"
    Rails.cache.write(test_key, "ok", expires_in: 10.seconds)
    result = Rails.cache.read(test_key) == "ok"
    Rails.cache.delete(test_key)
    result ? { status: "ok" } : { status: "error", message: "Cache read/write mismatch" }
  rescue StandardError => e
    { status: "error", message: e.message }
  end

  # Verify Solid Queue is healthy by checking:
  #
  # 1. Process heartbeat -- at least one Solid Queue process has sent a
  #    heartbeat within the staleness threshold (default: 5 minutes).
  #    A stale heartbeat suggests all workers have crashed or frozen.
  #
  # 2. Stuck jobs -- no jobs have been in the "claimed" state longer
  #    than the stuck-job threshold (default: 5 minutes). A stuck
  #    claimed job suggests a worker died mid-execution.
  #
  # Returns a rich status object with diagnostic details so operators
  # can quickly identify the failure mode.
  def check_queue
    result = { status: "ok" }

    # -- Heartbeat freshness --
    latest_process = SolidQueue::Process
                     .order(last_heartbeat_at: :desc)
                     .first

    if latest_process.nil?
      # No processes registered at all. This is expected during initial
      # deployment before workers start, but degraded in steady state.
      result[:status] = "error"
      result[:message] = "No Solid Queue processes registered"
      return result
    end

    heartbeat_age = Time.current - latest_process.last_heartbeat_at
    result[:last_heartbeat_at] = latest_process.last_heartbeat_at.iso8601
    result[:heartbeat_age_seconds] = heartbeat_age.round

    if heartbeat_age > QUEUE_HEARTBEAT_STALENESS_THRESHOLD
      result[:status] = "error"
      result[:message] =
        "Queue processor heartbeat is stale " + "(#{heartbeat_age.round}s old, threshold: " + "#{QUEUE_HEARTBEAT_STALENESS_THRESHOLD.to_i}s)"
      return result
    end

    # -- Stuck jobs --
    stuck_cutoff = STUCK_JOB_THRESHOLD.ago
    stuck_count = SolidQueue::ClaimedExecution
                  .where("created_at < ?", stuck_cutoff)
                  .count

    result[:stuck_jobs] = stuck_count

    if stuck_count > 0
      result[:status] = "error"
      result[:message] = "#{stuck_count} job(s) stuck in claimed state " + "for over #{STUCK_JOB_THRESHOLD.to_i / 60} minutes"
      return result
    end

    # -- Summary stats (informational, not failure conditions) --
    result[:total_pending] = SolidQueue::ReadyExecution.count
    result[:total_scheduled] = SolidQueue::ScheduledExecution.count
    result[:processes] = SolidQueue::Process.count

    result
  rescue StandardError => e
    { status: "error", message: e.message }
  end
end
