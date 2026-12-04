# frozen_string_literal: true

# Controller: ContactSalesController
# Handles contact sales form submissions. Public endpoint (no auth required),
# throttled per visitor in config/initializers/rack_attack.rb.
# Skips Pundit verification since this is a public unauthenticated endpoint.
module Api
  module V1
    class ContactSalesController < BaseController
      # reject_disabled_user! stays: it passes anonymous visitors through and
      # still refuses a suspended account that sends its token.
      skip_before_action :authenticate_user!
      skip_before_action :enforce_active_subscription, raise: false
      skip_before_action :set_current_workspace
      skip_before_action :enforce_api_key_plan!

      # Skip Pundit - this is a public unauthenticated endpoint
      skip_after_action :verify_authorized
      skip_after_action :verify_policy_scoped

      # POST /v1/contact_sales
      # Emails a contact sales inquiry to AdminMailer.sales_inbox.
      def create
        inquiry = ContactSalesInquiry.new(params.permit(*ContactSalesInquiry::FIELDS))

        return render_validation_error(inquiry.errors, message: inquiry.errors.full_messages.to_sentence) unless inquiry.valid?

        AdminMailer.contact_sales_inquiry(**inquiry.to_h).deliver_later

        render json: { message: "Thanks! We will be in touch shortly." }
      end
    end
  end
end
