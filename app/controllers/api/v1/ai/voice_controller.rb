# frozen_string_literal: true

# Controller: Ai::VoiceController
# Handles AI voice synthesis and transcription.
# Authorized via workspace membership.
module Api
  module V1
    module Ai
      class VoiceController < BaseController
        before_action :set_current_workspace

        # Skip policy_scope - voice actions are not standard resource listings
        skip_after_action :verify_policy_scoped

        # POST /api/v1/workspaces/:workspace_id/ai/voice/synthesize
        def synthesize
          authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
          text = params.require(:text)
          voice_id = params[:voice_id]
          service = ::Ai::VoiceService.new
          result = service.synthesize(text: text, voice_id: voice_id)
          render json: { data: result }
        end

        # POST /api/v1/workspaces/:workspace_id/ai/voice/transcribe
        def transcribe
          authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
          audio = params.require(:audio)
          service = ::Ai::VoiceService.new
          result = service.transcribe(audio: audio)
          render json: { data: result }
        end
      end
    end
  end
end
