# frozen_string_literal: true

require "ruby_pi"

# ElevenLabsVoiceExtension — Voice synthesis extension for the Olli avatar.
# Extends ::RubyPi::Extensions::Base to hook into agent lifecycle events.
# Triggers ElevenLabs TTS on agent_end and emits audio via the SSE stream.
#
# This extension follows the ruby-pi extension pattern:
#   - Subclasses ::RubyPi::Extensions::Base
#   - Registers event hooks via the on_event DSL
#   - Auto-subscribes to lifecycle events when registered with an agent
#
# Usage:
#   agent = ::RubyPi::Agent.new(...)
#   agent.use(ElevenLabsVoiceExtension) if voice_enabled?
#
# Required env vars:
#   ELEVENLABS_API_KEY — ElevenLabs API key
#   ELEVENLABS_VOICE_ID — Voice ID to use (default: "21m00Tcm4TlvDq8ikWAM" — Rachel)
#   AVATAR_VOICE_ENABLED — Feature flag (default: false)

module Ai
  class ElevenLabsVoiceExtension < ::RubyPi::Extensions::Base
    # Synthesize speech when the agent completes its response.
    # Runs in a background thread to avoid blocking the SSE stream.
    # Short-circuits immediately if voice is disabled or content is blank.
    on_event :agent_end do |data, agent|
      next unless ElevenLabsVoiceExtension.enabled?
      next if data[:content].blank?

      # Run synthesis in a background thread to avoid blocking the SSE stream.
      # The thread handles its own error reporting so failures don't propagate
      # to the main request thread.
      Thread.new do
        ElevenLabsVoiceExtension.synthesize_and_emit(data[:content], agent)
      rescue => e
        Rails.logger.error("[Voice] ElevenLabs synthesis failed: #{e.message}")
        Rails.logger.error("[Voice] Backtrace: #{e.backtrace&.first(5)&.join("\n")}")
      end
    end

    # Extension name identifier used by the ruby-pi registry
    def self.name
      "elevenlabs_voice"
    end

    # Returns true if voice integration is enabled and properly configured.
    # Checks both the feature flag and the presence of the API key.
    # When disabled, the on_event hook short-circuits immediately with no overhead.
    def self.enabled?
      ENV.fetch("AVATAR_VOICE_ENABLED", "false") == "true" &&
        ENV["ELEVENLABS_API_KEY"].present?
    end

    # Synthesizes text to speech via ElevenLabs and emits the audio data
    # as a base64-encoded audio_chunk event through the agent's event system.
    #
    # @param text [String] The text to synthesize (agent response content)
    # @param agent [::RubyPi::Agent] The agent instance to emit events on
    def self.synthesize_and_emit(text, agent)
      # Use the standalone ElevenLabsClient for TTS synthesis.
      # This is separate from the existing Ai::VoiceService to keep
      # the ruby-pi extension self-contained and decoupled.
      audio_data = ElevenLabsClient.new.synthesize(
        text: text,
        voice_id: ENV.fetch("ELEVENLABS_VOICE_ID", "21m00Tcm4TlvDq8ikWAM")
      )

      # Emit audio event so the SSE stream can deliver it to the frontend.
      # The audio is base64-encoded for safe JSON transport over SSE.
      agent.emit(:audio_chunk, {
        audio_base64: Base64.strict_encode64(audio_data),
        mime_type: "audio/mpeg",
        text: text
      })
    end
  end
end
