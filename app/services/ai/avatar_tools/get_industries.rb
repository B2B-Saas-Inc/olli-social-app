# frozen_string_literal: true

module Ai
  module AvatarTools
    # Lists industries configured for the workspace.
    class GetIndustries < BaseTool
      def self.definition
        {
          name: "get_industries",
          description: "List industries configured for the workspace.",
          parameters: { type: "object", properties: {
            search: { type: "string", description: "Search industries by name" },
            limit: { type: "integer", description: "Max results (default: 50)" }
          } }
        }
      end

      def call(input)
        industries = workspace.industries
        industries = industries.search_by_name(input["search"]) if input["search"].present?
        industries = industries.limit(input["limit"] || 50).order(name: :asc)
        {
          industries: industries.map { |i| { id: i.id, name: i.name, description: i.description, campaigns_count: i.campaigns.count } },
          total: industries.count
        }
      end
    end
  end
end
