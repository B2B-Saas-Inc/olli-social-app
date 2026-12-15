# frozen_string_literal: true

require "net/http"

module Ai
  class VoiceService
    ELEVENLABS_API_URL = "https://api.elevenlabs.io/v1"
    DEFAULT_VOICE_ID = ENV.fetch("ELEVENLABS_OLLI_VOICE_ID") { ENV.fetch("ELEVENLABS_VOICE_ID", "21m00Tcm4TlvDq8ikWAM") }
    MODEL_ID = "eleven_turbo_v2_5"
    # scribe_v1 is deprecated; scribe_v2 takes the same request.
    STT_MODEL_ID = ENV.fetch("ELEVENLABS_STT_MODEL_ID", "scribe_v2")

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
        raise VoiceServiceError, "ElevenLabs TTS failed (#{response.status}): #{error_body["detail"] || error_body}"
      end

      {
        audio_data: response.body,
        content_type: "audio/mpeg"
      }
    end

    # Convert speech audio to text using ElevenLabs STT API. The provider takes
    # the recording as the multipart field "file", with its real format.
    # Returns: { text: "transcribed content", language: "en" }
    def transcribe(audio_data:, content_type:, filename:)
      uri = URI("#{ELEVENLABS_API_URL}/speech-to-text")
      request = Net::HTTP::Post.new(uri)
      request["xi-api-key"] = @api_key
      request["Accept"] = "application/json"
      request.set_form(
        [
          ["model_id", STT_MODEL_ID],
          ["file", StringIO.new(audio_data), { filename: filename, content_type: content_type }]
        ],
        "multipart/form-data"
      )

      response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 10, read_timeout: 60) do |http|
        http.request(request)
      end

      unless response.is_a?(Net::HTTPSuccess)
        error_body = begin
          JSON.parse(response.body.to_s)
        rescue JSON::ParserError
          { "detail" => response.body }
        end
        raise VoiceServiceError, "ElevenLabs STT failed (#{response.code}): #{error_body["detail"] || error_body}"
      end

      result = JSON.parse(response.body)

      {
        text: result["text"].to_s.strip,
        language: result["language_code"] || "en"
      }
    rescue Timeout::Error, SocketError, SystemCallError, IOError, OpenSSL::SSL::SSLError, JSON::ParserError => e
      raise VoiceServiceError, "ElevenLabs STT request failed: #{e.class}"
    end

    # List available voices
    def available_voices
      response = connection.get("voices") do |req|
        req.headers["xi-api-key"] = @api_key
      end

      raise VoiceServiceError, "Failed to fetch voices (#{response.status})" unless response.success?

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
        f.request :url_encoded
        f.adapter Faraday.default_adapter
        f.options.timeout = 30
        f.options.open_timeout = 10
      end
    end
  end
end
