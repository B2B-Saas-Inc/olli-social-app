# frozen_string_literal: true

module Api
  module V1
    # The people who left their name and email on the workspace's Link in bio
    # page. Their details are personal data, so only admins see, download or
    # delete them.
    class BioSignupsController < BaseController
      require_module :link_in_bio

      PER_PAGE = 50
      CSV_FORMULA_START = /\A[=+\-@\t\r]/

      before_action :set_page
      before_action -> { authorize @page, :update? }
      before_action :set_signup, only: %i[destroy resend]

      # GET /v1/workspaces/:workspace_id/bio_page/signups?page=
      def index
        skip_policy_scope # the page itself was authorized above; its sign-ups follow it
        scope = @page.signups.newest
        number = [params[:page].to_i, 1].max
        rows = scope.offset((number - 1) * PER_PAGE).limit(PER_PAGE + 1).to_a
        render json: { data: rows.first(PER_PAGE).map { |signup| serialize(signup) },
                       meta: { total: scope.count, page: number, has_more: rows.size > PER_PAGE } }
      end

      # GET /v1/workspaces/:workspace_id/bio_page/signups/export: the whole list as a CSV file.
      def export
        send_data csv, type: "text/csv; charset=utf-8", disposition: "attachment",
                       filename: "signups-#{@page.handle}-#{Date.current.iso8601}.csv"
      end

      # DELETE /v1/workspaces/:workspace_id/bio_page/signups/:id
      def destroy
        @signup.destroy!
        head :no_content
      end

      # POST /v1/workspaces/:workspace_id/bio_page/signups/:id/resend
      def resend
        return render_error("Add a webhook address first.", code: "NO_WEBHOOK") unless form.webhook_url

        @signup.update_columns(webhook_status: "pending", webhook_error: nil, webhook_attempts: 0, updated_at: Time.current)
        ::BioPages::SignupWebhookJob.perform_later(@signup.id)
        render json: { data: serialize(@signup) }
      end

      # POST /v1/workspaces/:workspace_id/bio_page/signups/test_webhook
      # Sends a sample sign-up to the saved webhook address and says what came back.
      def test_webhook
        return render_error("Save a webhook address first.", code: "NO_WEBHOOK") unless form.webhook_url

        sample = ::BioSignup.new(id: SecureRandom.uuid, bio_page: @page, name: "Test Person", email: "test@example.com", created_at: Time.current)
        body = ::BioPages::SignupWebhookJob.payload(sample, event: "bio_page.test")
        delivery = ::BioPages::WebhookDelivery.new(form.webhook_url, form.secret)
        render json: { data: { ok: true, status: delivery.call(event: body[:event], id: body[:id], data: body[:data], page: body[:page]) } }
      rescue ::BioPages::WebhookDelivery::Failed => e
        render_error(e.message, code: "WEBHOOK_FAILED")
      end

      private

      def set_page
        @page = current_workspace.bio_pages.where(workspace_membership_id: nil).first
        return if @page

        authorize BioPage.new(workspace: current_workspace), :show?
        render_error("Make your page first.", status: :not_found, code: "NO_PAGE")
      end

      def set_signup
        @signup = @page.signups.find(params[:id])
      end

      def form
        @page.signup_form
      end

      def serialize(signup)
        { id: signup.id, name: signup.name, email: signup.email, created_at: signup.created_at,
          webhook_status: signup.webhook_status, webhook_error: signup.webhook_error, webhook_attempts: signup.webhook_attempts }
      end

      # UTF-8 with a byte-order mark so a spreadsheet reads accents right. A cell
      # that starts like a formula is made text, so opening the file runs nothing.
      def csv
        rows = @page.signups.newest.map { |signup| [signup.name, signup.email, signup.created_at.utc.iso8601] }
        lines = [%w[name email signed_up_at], *rows].map { |row| row.map { |cell| csv_cell(cell) }.join(",") }
        "﻿#{lines.join("\r\n")}\r\n"
      end

      def csv_cell(value)
        text = value.to_s
        text = "'#{text}" if text.match?(CSV_FORMULA_START)
        %("#{text.gsub('"', '""')}")
      end
    end
  end
end
