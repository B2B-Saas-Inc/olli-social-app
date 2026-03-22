# frozen_string_literal: true

module Api
  module V1
    class ContactSalesController < BaseController
      skip_before_action :enforce_active_subscription, raise: false
      skip_before_action :set_current_workspace
      skip_before_action :enforce_api_key_plan!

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
