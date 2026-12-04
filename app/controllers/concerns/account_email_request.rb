# frozen_string_literal: true

# For public endpoints that email whoever owns an address. Every well-formed
# address gets the same answer after the same work, and AccountEmailJob does the
# rest, so neither the response nor its timing says whether an account exists.
module AccountEmailRequest
  extend ActiveSupport::Concern

  MAX_EMAIL_LENGTH = 254

  private

  def request_account_email(kind, sent:, refused:)
    email = params.permit(user: :email).dig(:user, :email).to_s.strip

    # Judged on the text alone, never on what is in the database.
    if email.length <= MAX_EMAIL_LENGTH && email.match?(Devise.email_regexp)
      AccountEmailJob.perform_later(kind, email)
      render json: { message: sent }, status: :ok
    else
      render json: {
        error: { code: "unprocessable_entity", message: refused, details: ["Enter a valid email address"] }
      }, status: :unprocessable_content
    end
  end
end
