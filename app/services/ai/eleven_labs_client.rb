# frozen_string_literal: true

# ElevenLabsClient — HTTP client for the ElevenLabs text-to-speech API.
# Handles authentication, request formatting, retry logic, and response parsing.
#
# This client is used by Ai::AvatarService#emit_voice_chunk to synthesize
# avatar responses after the ruby-pi agent has produced its final answer.
# It is intentionally separate from Ai::VoiceService so the avatar voice path
# stays decoupled from broader voice features and remains independently testable.
#
# API docs: https://api.elevenlabs.io/docs
#
# Usage:
#   client = ElevenLabsClient.new
#   audio_bytes = client.synthesize(text: "Hello world", voice_id: "abc123")
#
# Required env vars:
#   ELEVENLABS_API_KEY — ElevenLabs API key

module Ai
  class ElevenLabsClient
    # ElevenLabs REST API base URL
    ELEVENLABS_API_URL = "https://api.elevenlabs.io/v1"

    # Default TTS model — multilingual v2 for best quality and language support
    DEFAULT_MODEL = "eleven_multilingual_v2"

    # Default voice settings tuned for natural conversational output.
    # - stability: 0.5 — balanced between expressive and consistent
    # - similarity_boost: 0.75 — strong voice similarity with some variation
    # - style: 0.0 — neutral style (no exaggeration)
    # - use_speaker_boost: true — enhances voice clarity
    DEFAULT_VOICE_SETTINGS = {
      stability: 0.5,
      similarity_boost: 0.75,
      style: 0.0,
      use_speaker_boost: true
    }.freeze

    # Maximum text length accepted by the ElevenLabs API
    MAX_TEXT_LENGTH = 5000

    # Initialize the client with an API key.
    # Defaults to the ELEVENLABS_API_KEY environment variable.
    #
    # @param api_key [String] ElevenLabs API key
    # @raise [KeyError] if ELEVENLABS_API_KEY is not set and no key is provided
    def initialize(api_key: ENV.fetch("ELEVENLABS_API_KEY"))
      @api_key = api_key
      @connection = build_connection
    end

    # Synthesizes text to speech and returns raw audio bytes (MP3 format).
    #
    # @param text [String] Text to synthesize (truncated to MAX_TEXT_LENGTH chars)
    # @param voice_id [String] ElevenLabs voice ID
    # @param model_id [String] TTS model ID (default: eleven_multilingual_v2)
    # @param voice_settings [Hash] Voice settings override (stability, similarity_boost, etc.)
    # @return [String] Raw audio bytes (MP3)
    # @raise [ElevenLabsError] if the API returns a non-success status
    def synthesize(text:, voice_id:, model_id: DEFAULT_MODEL, voice_settings: DEFAULT_VOICE_SETTINGS)
      response = @connection.post(
        "/v1/text-to-speech/#{voice_id}",
        {
          text: text.truncate(MAX_TEXT_LENGTH),
          model_id: model_id,
          voice_settings: voice_settings
        }.to_json
      )

      unless response.success?
        # Parse error details from the response body if possible
        error_detail = begin
          JSON.parse(response.body)["detail"] || response.body
        rescue JSON::ParserError
          response.body
        end
        raise ElevenLabsError, "TTS failed (#{response.status}): #{error_detail}"
      end

      response.body
    end

    private

    # Builds the Faraday connection with retry logic, authentication headers,
    # and appropriate content negotiation headers.
    #
    # Retry config: up to 2 retries with 1-second interval on transient failures
    # (5xx, timeouts, network errors).
    def build_connection
      Faraday.new(url: ELEVENLABS_API_URL) do |f|
        f.request :retry, max: 2, interval: 1.0, retry_statuses: [429, 500, 502, 503]
        f.headers["xi-api-key"] = @api_key
        f.headers["Content-Type"] = "application/json"
        f.headers["Accept"] = "audio/mpeg"
        f.options.timeout = 30
        f.options.open_timeout = 10
      end
    end
  end

  # Custom error class for ElevenLabs API failures.
  # Wraps HTTP errors with context about the failed operation.
  class ElevenLabsError < StandardError; end
end
