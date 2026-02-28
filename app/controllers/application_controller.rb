class ApplicationController < ActionController::API
include Devise::Controllers::Helpers
include Pundit::Authorization
include Pagy::Backend

before_action :authenticate_user!

rescue_from ActiveRecord::RecordNotFound, with: :not_found
rescue_from ActiveRecord::RecordInvalid, with: :unprocessable_entity_error
rescue_from ActionController::ParameterMissing, with: :bad_request
rescue_from Pundit::NotAuthorizedError, with: :forbidden
rescue_from JWT::DecodeError, with: :unauthorized_error
rescue_from JWT::ExpiredSignature, with: :unauthorized_error

private

def not_found(exception = nil)
render json: {
error: {
code: "not_found",
message: exception&.message || "Resource not found"
}
}, status: :not_found
end

def unprocessable_entity_error(exception)
render json: {
error: {
code: "unprocessable_entity",
message: "Validation failed",
details: exception.record&.errors&.full_messages || [exception.message]
}
}, status: :unprocessable_entity
end

def bad_request(exception)
render json: {
error: {
code: "bad_request",
message: exception.message
}
}, status: :bad_request
end

def forbidden(_exception = nil)
render json: {
error: {
code: "forbidden",
message: "You do not have permission to perform this action"
}
}, status: :forbidden
end

def unauthorized_error(_exception = nil)
render json: {
error: {
code: "unauthorized",
message: "You must be signed in to perform this action"
}
}, status: :unauthorized
end

def render_error(message, status: :unprocessable_entity, code: nil, details: nil)
render json: {
error: {
code: code || status.to_s,
message: message,
details: details
}.compact
}, status: status
end

def render_success(data = nil, message: nil, status: :ok)
body = {}
body[:data] = data if data
body[:message] = message if message
render json: body, status: status
end

# Append user/workspace info to Lograge
def append_info_to_payload(payload)
super
payload[:user_id] = warden.user&.id rescue nil
payload[:workspace_id] = @current_workspace&.id
end
end

