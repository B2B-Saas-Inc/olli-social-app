# frozen_string_literal: true

module Api
  module V1
    module Ai
      class VoiceController < BaseController
        before_action :set_current_workspace

        # POST /api/v1/workspaces/:workspace_id/ai/voice/synthesize
        def synthesize
          text = params.require(:text)
          voice_id = params[:voice_id]

          service = ::Ai::VoiceService.new
          result = service.synthesize(text: text, voice_id: voice_id)

          send_data result[:audio_data],
                    type: result[:content_type],
                    disposition: "inline"
        end

        # POST /api/v1/workspaces/:workspace_id/ai/voice/transcribe
        def transcribe
          audio_file = params.require(:audio)

          unless audio_file.respond_to?(:read)
            render_error("Audio file is required", status: :bad_request, code: "bad_request")
            return
          end

          audio_data = audio_file.read
          filename = audio_file.respond_to?(:original_filename) ? audio_file.original_filename : "audio.webm"

          service = ::Ai::VoiceService.new
          result = service.transcribe(audio_data: audio_data, filename: filename)

          render json: {
            data: {
              text: result[:text],
              language: result[:language]
            }
          }, status: :ok
        end

        rescue_from ::Ai::VoiceService::VoiceServiceError do |e|
          Rails.logger.error("[Voice] Service error: #{e.message}")
          render json: {
            error: { code: "voice_service_error", message: e.message }
          }, status: :service_unavailable
        end

        rescue_from ::Ai::VoiceService::ConfigurationError do |e|
          Rails.logger.error("[Voice] Configuration error: #{e.message}")
          render json: {
            error: { code: "voice_not_configured", message: "Voice service is not configured." }
          }, status: :service_unavailable
        end
      end
    end
  end
end

