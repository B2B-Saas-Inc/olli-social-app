# frozen_string_literal: true

# Standardized error response formatting for all API controllers.
#
# Provides helper methods that enforce a consistent JSON error envelope:
#
#   Single error:
#     { "error": { "code": "MACHINE_READABLE_CODE", "message": "Human readable" } }
#
#   Validation error:
#     { "error": { "code": "VALIDATION_ERROR", "message": "...",
#                  "details": { "field": ["error1", "error2"] } } }
#
# Include this concern in ApplicationController so every controller
# inherits the helpers. Prefer these methods over ad-hoc render calls
# to guarantee clients always receive the same error shape.
module ErrorResponse
  extend ActiveSupport::Concern

  private

  # Render a single error with a machine-readable code and human message.
  #
  #   render_error("Not found", status: :not_found, code: "NOT_FOUND")
  #
  # If +code+ is omitted it defaults to the uppercased status name
  # (e.g. :unprocessable_entity -> "UNPROCESSABLE_ENTITY").
  def render_error(message, status: :unprocessable_entity, code: nil, details: nil)
    resolved_code = code || Rack::Utils.status_code(status).to_s

    body = {
      error: {
        code: resolved_code.to_s.upcase,
        message: message
      }
    }

    # Attach field-level details for validation errors.
    body[:error][:details] = details if details.present?

    render json: body, status: status
  end

  # Render a validation error from an ActiveModel::Errors instance.
  #
  #   render_validation_error(user.errors)
  #
  # Produces:
  #   { "error": { "code": "VALIDATION_ERROR", "message": "Validation failed",
  #                "details": { "email": ["has already been taken"] } } }
  def render_validation_error(errors, message: "Validation failed")
    details = if errors.respond_to?(:messages)
                errors.messages.transform_values { |msgs| msgs.map(&:to_s) }
              elsif errors.respond_to?(:full_messages)
                { base: errors.full_messages }
              else
                { base: Array(errors) }
              end

    render_error(message, status: :unprocessable_entity, code: "VALIDATION_ERROR", details: details)
  end

  # Render a standardized not-found error.
  def render_not_found(message = "Resource not found")
    render_error(message, status: :not_found, code: "NOT_FOUND")
  end

  # Render a standardized unauthorized error.
  def render_unauthorized(message = "You must be signed in to perform this action")
    render_error(message, status: :unauthorized, code: "UNAUTHORIZED")
  end

  # Render a standardized forbidden error.
  def render_forbidden(message = "You do not have permission to perform this action")
    render_error(message, status: :forbidden, code: "FORBIDDEN")
  end

  # Render a standardized bad-request error.
  def render_bad_request(message)
    render_error(message, status: :bad_request, code: "BAD_REQUEST")
  end
end
