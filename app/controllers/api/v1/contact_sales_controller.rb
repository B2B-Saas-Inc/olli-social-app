# frozen_string_literal: true

# Controller: ContactSalesController
# Handles contact sales form submissions. Public endpoint (no auth required).
# Skips Pundit verification since this is a public unauthenticated endpoint.
module Api
  module V1
    class ContactSalesController < BaseController
      skip_before_action :enforce_active_subscription, raise: false
      skip_before_action :set_current_workspace
      skip_before_action :enforce_api_key_plan!

      # Skip Pundit - this is a public unauthenticated endpoint
      skip_after_action :verify_authorized
      skip_after_action :verify_policy_scoped

      # POST /api/v1/contact_sales
      # Sends a contact sales inquiry email to the admin team.
      def create
        AdminMailer.contact_sales_inquiry(
          name: params[:name],
          company: params[:company],
          email: params[:email],
          user_count: params[:user_count],
          message: params[:message]
        ).deliver_later

        render json: { message: "Thanks! We will be in touch shortly." }
      end
    end
  end
end
