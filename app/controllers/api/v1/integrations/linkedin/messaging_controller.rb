# frozen_string_literal: true

module Api
  module V1
    module Integrations
      module Linkedin
        class MessagingController < Integrations::BaseController
          before_action :require_integration
          before_action :check_messaging_access!

          rescue_from ::Linkedin::MessagingService::MessagingError do |e|
            render json: { error: { code: "messaging_error", message: e.message } }, status: :bad_gateway
          end

          rescue_from Faraday::Error do |e|
            Rails.logger.error("[Inbox] LinkedIn API error: #{e.class}: #{e.message}")
            render json: { error: { code: "linkedin_api_error", message: "LinkedIn API is temporarily unavailable." } }, status: :bad_gateway
          end

          # GET /api/v1/workspaces/:workspace_id/integrations/linkedin/messaging
          # Lists LinkedIn DM conversations for the connected user
          def conversations
            service = ::Linkedin::MessagingService.new(integration: current_user_integration)

            conversations_list = service.list_conversations(
              start: params.fetch(:start, 0).to_i,
              count: [params.fetch(:count, 20).to_i, 50].min
            )

            render json: {
              data: {
                conversations: conversations_list[:conversations],
                paging: conversations_list[:paging]
              }
            }, status: :ok
          end

          # GET /api/v1/workspaces/:workspace_id/integrations/linkedin/messaging/:conversation_id/messages
          # Fetch messages for a specific conversation
          def messages
            service = ::Linkedin::MessagingService.new(integration: current_user_integration)

            result = service.get_messages(
              conversation_id: params[:conversation_id],
              start: params.fetch(:start, 0).to_i,
              count: [params.fetch(:count, 20).to_i, 50].min
            )

            render json: {
              data: {
                messages: result[:messages],
                conversation_id: params[:conversation_id],
                paging: result[:paging]
              }
            }, status: :ok
          end

          # POST /api/v1/workspaces/:workspace_id/integrations/linkedin/messaging/:conversation_id/reply
          # Send a reply in an existing conversation
          def reply
            message_text = params.require(:message)
            service = ::Linkedin::MessagingService.new(integration: current_user_integration)

            result = service.send_reply(
              conversation_id: params[:conversation_id],
              message: message_text
            )

            render json: {
              data: {
                message: result[:message]
              }
            }, status: :created
          end

          # POST /api/v1/workspaces/:workspace_id/integrations/linkedin/messaging
          # Create a new conversation (send first DM to a LinkedIn member)
          def create
            recipient_id = params.require(:recipient_linkedin_id)
            message_text = params.require(:message)

            service = ::Linkedin::MessagingService.new(integration: current_user_integration)

            result = service.create_conversation(
              recipient_linkedin_id: recipient_id,
              message: message_text
            )

            render json: {
              data: {
                conversation: result[:conversation]
              }
            }, status: :created
          end

          private

          # Override platform detection — this controller is nested under linkedin/
          def controller_platform
            "linkedin"
          end

          # Find the LinkedIn integration for the current user (not workspace-level)
          def current_user_integration
            @current_user_integration ||= current_workspace.integrations.find_by!(
              platform: "linkedin",
              user_id: current_user.id,
              status: :active
            )
          rescue ActiveRecord::RecordNotFound
            render json: {
              error: {
                code: "integration_not_found",
                message: "No active LinkedIn integration found for your account. Please connect your LinkedIn account first."
              }
            }, status: :not_found
          end

          def check_messaging_access!
            enforcement = UsageEnforcementService.new(current_workspace)
            enforcement.check_feature_access!(:linkedin_messaging)
          rescue UsageEnforcementService::FeatureNotAvailableError => e
            render json: {
              error: { code: "feature_not_available", message: e.message }
            }, status: :payment_required
          end
        end
      end
    end
  end
end

