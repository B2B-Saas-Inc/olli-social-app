# frozen_string_literal: true

module Api
  module V1
    class ProductsController < BaseController
      before_action :set_product, only: [:show, :update, :destroy]

      # Skip policy_scope — products are scoped by workspace, not policy_scope
      skip_after_action :verify_policy_scoped, only: :index

      # GET /api/v1/workspaces/:workspace_id/products
      def index
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy

        products = current_workspace.products.includes(:members)
        products = products.search_by_name(params[:q]) if params[:q].present?
        products = products.order(:name)
        render_paginated(products, ProductSerializer)
      end

      # GET /api/v1/workspaces/:workspace_id/products/:id
      def show
        authorize @product
        render_resource(@product, ProductSerializer)
      end

      # POST /api/v1/workspaces/:workspace_id/products
      def create
        @product = current_workspace.products.build(product_params)
        @product.creator = current_user
        authorize @product
        if @product.save
          render_resource(@product, ProductSerializer, status: :created)
        else
          render_error("Validation failed", details: @product.errors.full_messages)
        end
      end

      # PATCH /api/v1/workspaces/:workspace_id/products/:id
      def update
        authorize @product
        if @product.update(product_params)
          render_resource(@product, ProductSerializer)
        else
          render_error("Validation failed", details: @product.errors.full_messages)
        end
      end

      # DELETE /api/v1/workspaces/:workspace_id/products/:id
      def destroy
        authorize @product
        @product.destroy!
        render json: { message: "Product deleted successfully." }, status: :ok
      end

      private

      def set_product
        @product = current_workspace.products.includes(:members).find(params[:id])
      end

      def product_params
        params.require(:product).permit(:name, :description, metadata: {})
      end
    end
  end
end
