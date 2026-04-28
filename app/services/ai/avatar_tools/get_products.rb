# frozen_string_literal: true

module Ai
  module AvatarTools
    # Lists products configured for the workspace.
    class GetProducts < BaseTool
      def self.definition
        {
          name: "get_products",
          description: "List products configured for the workspace.",
          parameters: { type: "object", properties: {
            search: { type: "string", description: "Search products by name" },
            limit: { type: "integer", description: "Max results (default: 50)" }
          } }
        }
      end

      def call(input)
        products = workspace.products
        products = products.search_by_name(input["search"]) if input["search"].present?
        products = products.limit(input["limit"] || 50).order(name: :asc)
        {
          products: products.map { |p| { id: p.id, name: p.name, description: p.description, url: p.url, category: p.category } },
          total: products.count
        }
      end
    end
  end
end
