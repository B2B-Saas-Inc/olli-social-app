# frozen_string_literal: true

module Api
module V1
class BaseController < ApplicationController
include Pagy::Backend
include Billable

  before_action :set_current_workspace, if: :workspace_scoped?
  before_action :enforce_api_key_plan!, if: :workspace_scoped?

  private

  def set_current_workspace  
    @current_workspace = current_user.workspaces.find_by!(slug: params[:workspace_id])  
  rescue ActiveRecord::RecordNotFound  
    # Try by UUID  
    @current_workspace = current_user.workspaces.find(params[:workspace_id])  
  end

  def current_workspace  
    @current_workspace  
  end

  def current_membership  
    @current_membership ||= current_user.membership_for(current_workspace)  
  end

  def workspace_scoped?  
    params[:workspace_id].present?  
  end

  def require_workspace_admin!  
    return if current_membership&.role_admin? || current_user.superadmin?  
    forbidden  
  end

  def require_superadmin!
    return if current_user.superadmin?
    forbidden
  end

  def require_pixel_tracking!
    return if PlanFeatureService.new(current_workspace).feature_enabled?(:pixel_tracking)

    render json: {
      error: { code: "plan_limit", message: "Pixel tracking requires a Team or Custom plan." }
    }, status: :payment_required
  end

  def require_api_access!
    return if PlanFeatureService.new(current_workspace).feature_enabled?(:api_access)

    render json: {
      error: { code: "plan_limit", message: "API access requires a Team or Custom plan." }
    }, status: :payment_required
  end

  # When a request is authenticated via API key (not JWT), verify the
  # workspace plan includes api_access. This lets users who belong to
  # both free and paid workspaces use keys only against paid ones.
  def enforce_api_key_plan!
    return unless api_key_request?
    require_api_access!
  end

  def api_key_request?
    auth_header = request.headers["Authorization"]
    auth_header&.start_with?("Bearer olli_sk_") || request.headers["X-API-Key"].present?
  end

  # Pagination helper  
  def paginate(collection)  
    pagy, records = pagy(collection, limit: pagination_params[:per_page])  
    [pagy, records]  
  end

  def pagination_params  
    {  
      page: params.fetch(:page, 1).to_i,  
      per_page: [params.fetch(:per_page, 25).to_i, 100].min  
    }  
  end

  def pagination_meta(pagy)  
    {  
      page: pagy.page,  
      per_page: pagy.limit,  
      total_count: pagy.count,  
      total_pages: pagy.pages  
    }  
  end

  def render_paginated(collection, serializer_class, **options)
    pagy, records = paginate(collection)
    hash = serializer_class.new(records, options).serializable_hash
    render json: {
      data: hash[:data],
      included: hash[:included],
      meta: pagination_meta(pagy)
    }.compact
  end

  def render_resource(resource, serializer_class, status: :ok, **options)
    hash = serializer_class.new(resource, options).serializable_hash
    render json: {
      data: hash[:data],
      included: hash[:included]
    }.compact, status: status
  end  
end  
end
end
