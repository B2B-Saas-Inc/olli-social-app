# frozen_string_literal: true

module Ai
  module AvatarTools
    # Lists Ideal Customer Profiles for the workspace.
    class GetIcps < BaseTool
      def self.definition
        {
          name: "get_icps",
          description: "List Ideal Customer Profiles (ICPs) configured for the workspace.",
          parameters: { type: "object", properties: {
            search: { type: "string", description: "Search ICPs by name" },
            limit: { type: "integer", description: "Max results (default: 50)" }
          } }
        }
      end

      def call(input)
        icps = workspace.icps
        icps = icps.search_by_name(input["search"]) if input["search"].present?
        icps = icps.limit(input["limit"] || 50).order(name: :asc)

        {
          icps: icps.map { |i|
            { id: i.id, name: i.name, description: i.description, job_titles: i.job_titles,
              company_size: i.company_size, seniority_level: i.seniority_level, campaigns_count: i.campaigns.count }
          },
          total: icps.count
        }
      end
    end
  end
end
