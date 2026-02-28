# frozen_string_literal: true
class HealthController < ApplicationController
  skip_before_action :authenticate_user!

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

  def check_database
    ActiveRecord::Base.connection.execute("SELECT 1")
    { status: "ok" }
  rescue => e
    { status: "error", message: e.message }
  end

  def check_cache
    test_key = "health_check_#{SecureRandom.hex(4)}"
    Rails.cache.write(test_key, "ok", expires_in: 10.seconds)
    result = Rails.cache.read(test_key) == "ok"
    Rails.cache.delete(test_key)
    result ? { status: "ok" } : { status: "error", message: "Cache read/write mismatch" }
  rescue => e
    { status: "error", message: e.message }
  end

  def check_queue
    # Verify Solid Queue is accessible
    SolidQueue::Job.count
    { status: "ok" }
  rescue => e
    { status: "error", message: e.message }
  end
end
