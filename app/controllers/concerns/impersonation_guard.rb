# frozen_string_literal: true

# An admin's impersonation token (Admin::WorkspacesController#impersonate) lets
# support see what a user sees, but not do what outlasts the support session.
module ImpersonationGuard
  extend ActiveSupport::Concern

  CLAIM = "impersonated_by"

  RESTRICTED_ACTIONS = %w[
    api/v1/auth/passwords#create
    api/v1/auth/passwords#update
    api/v1/users#destroy
    api/v1/api_keys#create
    api/v1/api_keys#destroy
    api/v1/support_identities#show
    api/v1/billing#checkout
    api/v1/billing#portal
    api/v1/billing#trial
    api/v1/admin/users#toggle_superadmin
  ].freeze

  included do
    before_action :refuse_restricted_impersonation
  end

  private

  def refuse_restricted_impersonation
    action = "#{controller_path}##{action_name}"
    return unless RESTRICTED_ACTIONS.include?(action)

    admin_id = impersonator_id
    return unless admin_id

    Rails.logger.warn("[Impersonation] Refused #{action} to admin #{admin_id}")
    render_error("This cannot be done while impersonating a user.",
                 status: :forbidden, code: "IMPERSONATION_RESTRICTED")
  end

  # The admin named by the request's token, if it is an impersonation token. A
  # token that does not verify signs nobody in, so it names nobody here.
  def impersonator_id
    token = Warden::JWTAuth::HeaderParser.from_env(request.env)
    token && Warden::JWTAuth::TokenDecoder.new.call(token)[CLAIM]
  rescue JWT::DecodeError
    nil
  end
end
