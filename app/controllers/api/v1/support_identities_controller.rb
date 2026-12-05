# frozen_string_literal: true

# Controller: SupportIdentitiesController
# The signed-in user's own PostHog Support identity, which the web app hands to
# posthog-js. There is no way to ask for anyone else's.
#
# The identity outlasts the session that asked for it, so it is refused to an
# API key here, and to an admin impersonating the user by ImpersonationGuard.
# Support staff read a customer's tickets in PostHog.
module Api
  module V1
    class SupportIdentitiesController < BaseController
      # Not workspace-scoped, whatever parameters the request carries
      skip_before_action :set_current_workspace, raise: false

      # GET /api/v1/profile/support_identity
      # data is null when identity verification is not configured.
      def show
        authorize current_user, :show?, policy_class: UserPolicy
        return refuse_api_key if api_key_request?

        response.headers["Cache-Control"] = "no-store"
        render json: { data: PosthogSupportIdentity.for(current_user) }
      end

      private

      def refuse_api_key
        render_error("An API key cannot read a support identity. Sign in to use support.",
                     status: :forbidden, code: "api_key_not_allowed")
      end
    end
  end
end
