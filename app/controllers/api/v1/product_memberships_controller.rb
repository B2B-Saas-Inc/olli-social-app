# frozen_string_literal: true

module Api
  module V1
    class ProductMembershipsController < BaseController
      before_action :set_product

      # Skip policy_scope — memberships are scoped by product, not policy_scope
      skip_after_action :verify_policy_scoped, only: :index

      # GET /api/v1/workspaces/:workspace_id/products/:product_id/memberships
      def index
        authorize @product, :show?

        memberships = @product.product_memberships.includes(:user)
        render_paginated(memberships, ProductMembershipSerializer, include: [:user])
      end

      # POST /api/v1/workspaces/:workspace_id/products/:product_id/memberships
      def create
        authorize @product, :update?

        result = ProductService.new(current_user, current_workspace).add_member(
          product: @product,
          user_id: params[:user_id]
        )

        if result[:success]
          render_resource(result[:membership], ProductMembershipSerializer, status: :created)
        else
          render_error(result[:error])
        end
      end

      # DELETE /api/v1/workspaces/:workspace_id/products/:product_id/memberships/:id
      def destroy
        authorize @product, :update?

        membership = @product.product_memberships.find(params[:id])
        membership.destroy!
        render json: { message: "Member removed from product." }, status: :ok
      end

      private

      def set_product
        @product = current_workspace.products.find(params[:product_id])
      end
    end
  end
end
