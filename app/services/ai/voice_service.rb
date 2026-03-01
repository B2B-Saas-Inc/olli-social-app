# frozen_string_literal: true

module Ai
  class VoiceService
    ELEVENLABS_API_URL = "https://api.elevenlabs.io/v1"
    DEFAULT_VOICE_ID = ENV.fetch("ELEVENLABS_OLLI_VOICE_ID") { ENV.fetch("ELEVENLABS_VOICE_ID", "21m00Tcm4TlvDq8ikWAM") }
    MODEL_ID = "eleven_turbo_v2_5"

    class VoiceServiceError < StandardError; end
    class ConfigurationError < VoiceServiceError; end

    def initialize
      @api_key = ENV.fetch("ELEVENLABS_API_KEY") { raise ConfigurationError, "ELEVENLABS_API_KEY is not set" }
    end

    # Convert text to speech using ElevenLabs API
    # Returns: { audio_data: binary_string, content_type: "audio/mpeg" }
    def synthesize(text:, voice_id: nil)
      voice = voice_id || DEFAULT_VOICE_ID

      response = connection.post("text-to-speech/#{voice}") do |req|
        req.headers["xi-api-key"] = @api_key
        req.headers["Content-Type"] = "application/json"
        req.headers["Accept"] = "audio/mpeg"
        req.body = {
          text: text,
          model_id: MODEL_ID,
          voice_settings: {
            stability: 0.5,
            similarity_boost: 0.8,
            style: 0.0,
            use_speaker_boost: true
          }
        }.to_json
      end

      unless response.success?
        error_body = begin
          JSON.parse(response.body)
        rescue JSON::ParserError
          { "detail" => response.body }
        end
        raise VoiceServiceError, "ElevenLabs TTS failed (#{response.status}): #{error_body['detail'] || error_body}"
      end

      {
        audio_data: response.body,
        content_type: "audio/mpeg"
      }
    end

    # Convert speech audio to text using ElevenLabs STT API
    # Returns: { text: "transcribed content", language: "en" }
    def transcribe(audio_data:, filename: "audio.webm")
      # Use ElevenLabs speech-to-text endpoint
      response = connection.post("speech-to-text") do |req|
        req.headers["xi-api-key"] = @api_key
        req.headers["Content-Type"] = "multipart/form-data"

        payload = {}
        payload[:audio] = Faraday::Multipart::FilePart.new(
          StringIO.new(audio_data),
          "audio/webm",
          filename
        )
        payload[:model_id] = "scribe_v1"

        req.body = payload
      end

      unless response.success?
        error_body = begin
          JSON.parse(response.body)
        rescue JSON::ParserError
          { "detail" => response.body }
        end
        raise VoiceServiceError, "ElevenLabs STT failed (#{response.status}): #{error_body['detail'] || error_body}"
      end

      result = JSON.parse(response.body)

      {
        text: result["text"],
        language: result["language_code"] || "en"
      }
    end

    # List available voices
    def available_voices
      response = connection.get("voices") do |req|
        req.headers["xi-api-key"] = @api_key
      end

      unless response.success?
        raise VoiceServiceError, "Failed to fetch voices (#{response.status})"
      end

      JSON.parse(response.body)["voices"]
    end

    # Check API health
    def health_check
      response = connection.get("user") do |req|
        req.headers["xi-api-key"] = @api_key
      end

      {
        healthy: response.success?,
        status: response.status
      }
    end

    private

    def connection
      @connection ||= Faraday.new(url: ELEVENLABS_API_URL) do |f|
        f.request :multipart
        f.request :url_encoded
        f.adapter Faraday.default_adapter
        f.options.timeout = 30
        f.options.open_timeout = 10
      end
    end
  end
end

