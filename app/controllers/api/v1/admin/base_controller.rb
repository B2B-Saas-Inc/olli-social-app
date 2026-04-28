# frozen_string_literal: true

# Controller: Api::V1::Admin::BaseController
# Base controller for all superadmin endpoints.
# Uses require_superadmin! instead of Pundit policies for authorization,
# so Pundit verification callbacks are explicitly skipped.
module Api
  module V1
    module Admin
      class BaseController < Api::V1::BaseController
        before_action :require_superadmin!
        skip_before_action :set_current_workspace

        # Admin controllers use require_superadmin! for authorization instead
        # of Pundit policies. Skip Pundit verification to avoid false failures.
        skip_after_action :verify_authorized
        skip_after_action :verify_policy_scoped
      end
    end
  end
end
