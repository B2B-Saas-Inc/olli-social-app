# frozen_string_literal: true

module Api
  module V1
    # The URLs Olli calls when a post is published or fails. Workspace admins
    # (the owner is one) manage them. The secret is generated here and shown
    # once, in the response that creates the endpoint.
    class WebhookEndpointsController < BaseController
      before_action :require_workspace_admin!
      before_action :set_endpoint, only: %i[show update destroy test]

      skip_after_action :verify_policy_scoped, only: :index

      # GET /api/v1/workspaces/:workspace_id/webhook_endpoints
      def index
        authorize current_workspace, :update?, policy_class: WorkspaceMemberPolicy
        endpoints = current_workspace.webhook_endpoints.order(:created_at)
        render json: { data: endpoints.map { |endpoint| serialize(endpoint) } }
      end

      # GET /api/v1/workspaces/:workspace_id/webhook_endpoints/:id
      def show
        authorize current_workspace, :update?, policy_class: WorkspaceMemberPolicy
        render json: { data: serialize(@endpoint) }
      end

      # POST /api/v1/workspaces/:workspace_id/webhook_endpoints
      # url, events (post.published, post.failed; default both), active.
      def create
        authorize current_workspace, :update?, policy_class: WorkspaceMemberPolicy
        endpoint = current_workspace.webhook_endpoints.build(create_params)
        endpoint.events = WebhookEndpoint::EVENTS if params[:events].nil?
        return render_validation_error(endpoint.errors) unless endpoint.save

        render json: { data: serialize(endpoint).merge(secret: endpoint.revealed_secret) }, status: :created
      end

      # PATCH /api/v1/workspaces/:workspace_id/webhook_endpoints/:id
      def update
        authorize current_workspace, :update?, policy_class: WorkspaceMemberPolicy
        return render_validation_error(@endpoint.errors) unless @endpoint.update(update_params)

        render json: { data: serialize(@endpoint) }
      end

      # DELETE /api/v1/workspaces/:workspace_id/webhook_endpoints/:id
      def destroy
        authorize current_workspace, :update?, policy_class: WorkspaceMemberPolicy
        @endpoint.destroy!
        head :no_content
      end

      # POST /api/v1/workspaces/:workspace_id/webhook_endpoints/:id/test
      # Queues one signed sample call (a post.published with "test": true). It
      # is made once and never retried.
      def test
        authorize current_workspace, :update?, policy_class: WorkspaceMemberPolicy
        delivery = @endpoint.deliveries.create!(event: "post.published", next_attempt_at: Time.current,
                                                payload: ::Webhooks::Payload.test(current_workspace.id))
        DeliverWebhookJob.perform_later(delivery.id)
        render json: { data: { delivery_id: delivery.id, request_id: delivery.request_id } }, status: :accepted
      end

      private

      def set_endpoint
        @endpoint = current_workspace.webhook_endpoints.find(params[:id])
      end

      def create_params
        params.permit(:url, :active, events: [])
      end

      def update_params
        params.permit(:url, :active, events: [])
      end

      def serialize(endpoint)
        { id: endpoint.id, url: endpoint.url, events: endpoint.events, active: endpoint.active,
          created_at: endpoint.created_at, updated_at: endpoint.updated_at }
      end
    end
  end
end
