# frozen_string_literal: true

# Sends the email behind the public confirmation-resend and password-reset
# endpoints. The lookup happens here, not in the request, so that those requests
# do the same work whether or not the address is registered.
class AccountEmailJob < ApplicationJob
  # The argument is an address typed by an anonymous visitor.
  self.log_arguments = false

  # A failed send is not reported to the visitor, so try again.
  retry_on StandardError, wait: :polynomially_longer, attempts: 3

  def perform(kind, email)
    case kind
    when :confirmation then User.send_confirmation_instructions(email: email)
    when :password_reset then User.send_reset_password_instructions(email: email)
    else raise ArgumentError, "unknown account email: #{kind.inspect}"
    end
  end
end
