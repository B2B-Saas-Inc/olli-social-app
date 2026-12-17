# frozen_string_literal: true

# Per-service circuit breaker instances for external API calls.
#
# Each breaker tracks consecutive failures independently. When a service
# hits its failure threshold, calls are rejected immediately (fail fast)
# for the cooldown period, preventing cascading failures from exhausting
# the Puma thread pool.
#
# Thresholds and cooldowns are tuned per service:
# - LinkedIn API: 5 failures / 60s cooldown (flaky API, generous threshold)
# - Gemini AI:    3 failures / 30s cooldown (fast fallback to Anthropic)
# - Anthropic AI: 3 failures / 30s cooldown (fast fallback to Gemini)
# - OpenAI:       3 failures / 30s cooldown (fast fallback to the other provider)
# - PostHog:      5 failures / 60s cooldown (non-critical analytics)
# - Slack:        3 failures / 60s cooldown
# - ElevenLabs:   3 failures / 30s cooldown
# - TypeSafe Jev: 3 failures / 30s cooldown (evals are skipped while open)
#
# See MEDIUM-10 in the task list / MEDIUM-7 in the audit report.
Rails.application.config.after_initialize do
  Rails.application.config.circuit_breakers = {
    linkedin: CircuitBreaker.new(service: "LinkedIn API", threshold: 5, cooldown: 60),
    gemini: CircuitBreaker.new(service: "Gemini AI", threshold: 3, cooldown: 30),
    anthropic: CircuitBreaker.new(service: "Anthropic AI", threshold: 3, cooldown: 30),
    openai: CircuitBreaker.new(service: "OpenAI", threshold: 3, cooldown: 30),
    posthog: CircuitBreaker.new(service: "PostHog", threshold: 5, cooldown: 60),
    slack: CircuitBreaker.new(service: "Slack API", threshold: 3, cooldown: 60),
    elevenlabs: CircuitBreaker.new(service: "ElevenLabs", threshold: 3, cooldown: 30),
    typesafe: CircuitBreaker.new(service: "TypeSafe Jev", threshold: 3, cooldown: 30)
  }.freeze
end
