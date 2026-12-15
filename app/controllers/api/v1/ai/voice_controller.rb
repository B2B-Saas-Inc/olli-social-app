# frozen_string_literal: true

# Controller: Ai::VoiceController
# Spoken replies and voice input for the avatar. Authorized via workspace
# membership, and only on plans that include avatar chat.
module Api
  module V1
    module Ai
      class VoiceController < BaseController
        require_feature :avatar_chat

        # Skip policy_scope - voice actions are not standard resource listings
        skip_after_action :verify_policy_scoped

        MAX_TEXT_LENGTH = 5_000
        MAX_AUDIO_BYTES = 10.megabytes

        # Formats browsers record in, and the file extension the provider expects.
        AUDIO_FORMATS = {
          "audio/webm" => "webm",
          "audio/ogg" => "ogg",
          "audio/mp4" => "mp4",
          "audio/x-m4a" => "m4a",
          "audio/aac" => "aac",
          "audio/mpeg" => "mp3",
          "audio/wav" => "wav",
          "audio/x-wav" => "wav"
        }.freeze

        rescue_from ::Ai::VoiceService::ConfigurationError do |e|
          Rails.error.report(e, handled: true, context: { feature: "avatar_voice" })
          render_error("Voice isn't available right now.", status: :service_unavailable, code: "voice_unavailable")
        end

        rescue_from ::Ai::VoiceService::VoiceServiceError, Faraday::Error do |e|
          Rails.error.report(e, handled: true, context: { feature: "avatar_voice" })
          render_error("The voice service didn't respond. Please try again.", status: :bad_gateway, code: "voice_failed")
        end

        # POST /api/v1/workspaces/:workspace_id/ai/voice/synthesize
        # Returns the MP3 bytes, which the client plays as a Blob.
        def synthesize
          authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
          text = params.require(:text).to_s
          return render_error("That reply is too long to read aloud.", status: :unprocessable_entity) if text.length > MAX_TEXT_LENGTH

          result = ::Ai::VoiceService.new.synthesize(text: text, voice_id: params[:voice_id].presence)
          send_data result[:audio_data], type: result[:content_type], disposition: "inline"
        end

        # POST /api/v1/workspaces/:workspace_id/ai/voice/transcribe
        # Takes a multipart "audio" upload; returns { data: { text, language } }.
        def transcribe
          authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
          upload = params.require(:audio)
          unless upload.respond_to?(:read) && upload.respond_to?(:content_type)
            return render_error("Send the recording as a file.", status: :unprocessable_entity)
          end

          content_type = upload.content_type.to_s.split(";").first.to_s.strip.downcase
          extension = AUDIO_FORMATS[content_type]
          return render_error("That audio format isn't supported.", status: :unsupported_media_type) unless extension
          return render_error("The recording is empty.", status: :unprocessable_entity) if upload.size.to_i.zero?
          if upload.size > MAX_AUDIO_BYTES
            return render_error("The recording is too long. Keep it under a few minutes.", status: 413,
                                                                                           code: "audio_too_large")
          end

          result = ::Ai::VoiceService.new.transcribe(
            audio_data: upload.read,
            content_type: content_type,
            filename: "recording.#{extension}"
          )
          render json: { data: result }
        end
      end
    end
  end
end
