# frozen_string_literal: true

# Controller: Api::V1::BaseController
# Base controller for all authenticated API endpoints. Provides workspace
# scoping, pagination, billing enforcement, and Pundit authorization verification.
#
# Security: Enforces that every action calls `authorize` (or `policy_scope` for
# index actions) via Pundit's verify_authorized/verify_policy_scoped callbacks.
# Controllers that use alternative auth mechanisms (e.g., require_superadmin!)
# must explicitly skip these callbacks.
module Api
  module V1
    class BaseController < ApplicationController
      include Pagy::Backend

      # Order matters: the subscription check (added by Billable) and the plan
      # check both read current_workspace. Subclasses inherit all three and must
      # not redeclare set_current_workspace, because that moves it behind the
      # checks: the subscription check then lets everyone through and the plan
      # check refuses every API key.
      before_action :set_current_workspace, if: :workspace_scoped?
      include Billable

      before_action :enforce_api_key_plan!, if: :workspace_scoped?

      # Pundit authorization enforcement: every action must call `authorize`
      # and every index action must call `policy_scope`. Controllers that
      # use alternative authorization (e.g., require_superadmin!) must
      # explicitly skip these callbacks.
      after_action :verify_authorized
      after_action :verify_policy_scoped, only: :index

      # Not a 401: it is the network sign-in that lapsed, not this session.
      rescue_from ::Social::ReconnectRequiredError do |error|
        render_error(error.message, code: "reconnect_required")
      end

      rescue_from ::UsageEnforcementService::MemberLimitError do |error|
        render_error(error.message, code: "member_limit_reached")
      end

      # A time the workspace's posting-window policy refuses (spec 8.5).
      rescue_from ::Posting::WindowCheck::Refused do |error|
        render_error(error.message, status: error.status, code: error.code)
      end

      # Closes a module's endpoints while its feature flag is off for the
      # workspace. Declare it above the controller's other filters, so a closed
      # module neither looks up records nor offers an upgrade.
      def self.require_module(flag, **)
        before_action(-> { require_module!(flag) }, **)
      end

      private

      def newsletter_accounts
        SocialAccount.destinations_for(current_user, current_workspace)
                     .where(platform: "linkedin", account_type: "organization").select(&:connected?)
      end

      # A requested post time: an ISO 8601 string passes through; "next_open_slot"
      # becomes the first open posting slot for these accounts and this person.
      # Raises Social::Composer::Invalid when there is none.
      # Runs the block under the workspace's slot lock when the post takes the
      # next open slot (Posting::Slots.booking), so two requests cannot take
      # the same one; otherwise just runs it.
      def slot_booking(requested, &)
        return yield unless requested.to_s == "next_open_slot"

        ::Posting::Slots.booking(current_workspace, &)
      end

      def scheduled_time(requested, account_ids)
        return requested unless requested.to_s == "next_open_slot"

        slot = ::Posting::Slots.new(workspace: current_workspace, account_ids: account_ids, author: current_user).next_slot
        raise ::Social::Composer::Invalid, ["There is no open posting slot in the next four weeks."] unless slot

        # The web app picks its slot first and sends the time; an API key here is
        # nearly always the MCP server.
        ::Posting::Telemetry.next_slot_used(api_key_request? ? "mcp" : "api", workspace: current_workspace, user: current_user)
        slot[:at].iso8601
      end

      # Finds and sets the current workspace from the URL UUID or slug. The UUID
      # is tried first: a slug may look like one, and must not take over the
      # address of the workspace that owns that ID.
      #
      # SECURITY: a membership row alone is not access. Policies that go by
      # ownership of a record rely on inactive and pending members stopping here.
      def set_current_workspace
        @current_workspace = current_user.workspaces.find_by(id: workspace_identifier) ||
                             current_user.workspaces.find_by(slug: workspace_identifier)
        raise ActiveRecord::RecordNotFound, "Couldn't find Workspace" unless @current_workspace

        return forbidden if @newsletter_key && @current_workspace.id != @newsletter_key.newsletter_workspace_id

        forbidden unless current_user.may_act_in?(@current_workspace)
      end

      # The parameter that names the request's workspace.
      def workspace_identifier
        params[:workspace_id]
      end

      # Returns the current workspace (set by set_current_workspace).
      attr_reader :current_workspace

      # Returns the current user's active membership in the current workspace.
      def current_membership
        return @current_membership if defined?(@current_membership)

        @current_membership = current_user.workspace_memberships.active_members.find_by(workspace: current_workspace)
      end

      # Returns true if the request names a workspace.
      def workspace_scoped?
        workspace_identifier.present?
      end

      # Requires the current user to be a workspace admin or superadmin.
      def require_workspace_admin!
        return if current_membership&.role_admin? || current_user.superadmin?

        forbidden
      end

      # Requires the current user to be a superadmin.
      def require_superadmin!
        return if current_user.superadmin?

        forbidden
      end

      # Answers as if the endpoint did not exist unless the flag is on. Reads the
      # same flags as the plan_features endpoint, which the web app goes by.
      def require_module!(flag)
        return if FeatureFlagService.flags_for(workspace: current_workspace, user: current_user)[flag.to_s] == true

        render json: {
          error: { code: "module_disabled", message: "This feature is not enabled for this workspace." }
        }, status: :not_found
      end

      # Requires the workspace plan to include pixel tracking.
      def require_pixel_tracking!
        return if PlanFeatureService.new(current_workspace).feature_enabled?(:pixel_tracking)

        render json: {
          error: { code: "plan_limit", message: "Pixel tracking requires a Team or Custom plan." }
        }, status: :payment_required
      end

      # Requires the workspace plan to include API access.
      def require_api_access!
        return if PlanFeatureService.new(current_workspace).feature_enabled?(:api_access)

        render json: {
          error: { code: "plan_limit", message: "API access requires a Team or Custom plan." }
        }, status: :payment_required
      end

      # Enforces API key plan access for workspace-scoped requests.
      def enforce_api_key_plan!
        return unless api_key_request?

        require_api_access!
      end

      # Returns true if the request uses an API key or an agent's OAuth token
      # (not the web app's JWT). Both are held by software acting for the person,
      # so what is closed to one is closed to the other.
      def api_key_request?
        auth_header = request.headers["Authorization"]
        auth_header&.start_with?("Bearer olli_sk_") || agent_token_request? || request.headers["X-API-Key"].present?
      end

      # Pagination helper: paginates a collection using Pagy.
      def paginate(collection)
        pagy, records = pagy(collection, limit: pagination_params[:per_page])
        [pagy, records]
      end

      # Extracts and validates pagination parameters from the request.
      def pagination_params
        {
          page: params.fetch(:page, 1).to_i,
          per_page: [params.fetch(:per_page, 25).to_i, 100].min
        }
      end

      # Builds pagination metadata from a Pagy instance.
      def pagination_meta(pagy)
        {
          page: pagy.page,
          per_page: pagy.limit,
          total_count: pagy.count,
          total_pages: pagy.pages
        }
      end

      # Renders a paginated collection with a serializer.
      # meta: extra keys for the response's meta, beside the pagination.
      def render_paginated(collection, serializer_class, meta: {}, **options)
        pagy, records = paginate(collection)
        hash = serializer_class.new(records, options).serializable_hash
        render json: {
          data: hash[:data],
          included: hash[:included],
          meta: pagination_meta(pagy).merge(meta)
        }.compact
      end

      # Renders a single resource with a serializer.
      def render_resource(resource, serializer_class, status: :ok, meta: nil, **options)
        hash = serializer_class.new(resource, options).serializable_hash
        render json: {
          data: hash[:data],
          included: hash[:included],
          meta: meta
        }.compact, status: status
      end
    end
  end
end
