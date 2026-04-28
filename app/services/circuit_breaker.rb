# frozen_string_literal: true

# Lightweight circuit breaker for external API calls.
#
# Tracks consecutive failures per named service. After the failure threshold
# is reached, the circuit "opens" and subsequent calls fail immediately
# (without making an HTTP request) for the configured cooldown period.
# After the cooldown, the circuit enters "half-open" state and allows one
# trial request. If it succeeds the circuit closes; if it fails the circuit
# reopens.
#
# Thread-safe via Mutex. State is stored in-memory (resets on restart).
#
# Usage:
#   breaker = CircuitBreaker.new(service: "linkedin", threshold: 3, cooldown: 60)
#   breaker.call { http_client.get("/api/v1/me") }
#
# See MEDIUM-7 in the audit report / MEDIUM-10 in the task list.
class CircuitBreaker
  class CircuitOpenError < StandardError; end

  # Valid circuit states.
  CLOSED    = :closed     # Normal operation -- requests flow through
  OPEN      = :open       # Failing -- requests are rejected immediately
  HALF_OPEN = :half_open  # Cooldown expired -- one trial request allowed

  # @param service [String] human-readable service name for logging
  # @param threshold [Integer] consecutive failures before opening (default: 3)
  # @param cooldown [Integer] seconds to wait before retrying (default: 60)
  def initialize(service:, threshold: 3, cooldown: 60)
    @service = service
    @threshold = threshold
    @cooldown = cooldown
    @mutex = Mutex.new
    @state = CLOSED
    @failure_count = 0
    @last_failure_at = nil
  end

  # Execute a block through the circuit breaker.
  #
  # When the circuit is closed, the block runs normally.
  # When the circuit is open, raises CircuitOpenError immediately.
  # When the circuit is half-open, allows one trial request.
  #
  # @yield the HTTP request to protect
  # @return the block's return value
  # @raise [CircuitOpenError] when the circuit is open
  def call(&block)
    check_state!

    begin
      result = block.call
      record_success
      result
    rescue StandardError => e
      record_failure(e)
      raise
    end
  end

  # Return the current circuit state.
  #
  # @return [Symbol] :closed, :open, or :half_open
  def state
    @mutex.synchronize { @state }
  end

  # Return the current consecutive failure count.
  #
  # @return [Integer]
  def failure_count
    @mutex.synchronize { @failure_count }
  end

  private

  # Check whether the circuit allows a request to proceed.
  # Transitions from OPEN to HALF_OPEN if the cooldown has elapsed.
  # Raises CircuitOpenError if the circuit is still open.
  def check_state!
    @mutex.synchronize do
      case @state
      when CLOSED
        # Normal operation
      when OPEN
        if cooldown_elapsed?
          @state = HALF_OPEN
          Rails.logger.info("[CircuitBreaker] #{@service}: entering half-open state (cooldown elapsed)")
        else
          raise CircuitOpenError,
            "#{@service} circuit breaker is open (#{@failure_count} consecutive failures). " \
            "Retry after #{seconds_until_retry}s."
        end
      when HALF_OPEN
        # Allow one trial request through
      end
    end
  end

  # Record a successful call. Resets the circuit to CLOSED.
  def record_success
    @mutex.synchronize do
      if @state == HALF_OPEN
        Rails.logger.info("[CircuitBreaker] #{@service}: circuit closed (trial request succeeded)")
      end
      @failure_count = 0
      @state = CLOSED
      @last_failure_at = nil
    end
  end

  # Record a failed call. Opens the circuit when the threshold is reached.
  #
  # @param error [StandardError] the error that caused the failure
  def record_failure(error)
    @mutex.synchronize do
      @failure_count += 1
      @last_failure_at = Time.current

      if @state == HALF_OPEN
        @state = OPEN
        Rails.logger.warn(
          "[CircuitBreaker] #{@service}: circuit re-opened after failed trial request. " \
          "Error: #{error.class} - #{error.message}"
        )
      elsif @failure_count >= @threshold
        @state = OPEN
        Rails.logger.warn(
          "[CircuitBreaker] #{@service}: circuit opened after #{@failure_count} consecutive failures. " \
          "Calls will be skipped for #{@cooldown}s. Last error: #{error.class} - #{error.message}"
        )
      end
    end
  end

  # Check whether the cooldown period has elapsed since the last failure.
  def cooldown_elapsed?
    @last_failure_at && (Time.current - @last_failure_at) >= @cooldown
  end

  # Seconds remaining until the circuit can be retried.
  def seconds_until_retry
    return 0 unless @last_failure_at

    remaining = @cooldown - (Time.current - @last_failure_at)
    [remaining.ceil, 0].max
  end
end
