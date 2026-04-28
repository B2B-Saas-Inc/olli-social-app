# frozen_string_literal: true

module Ai
  module AvatarTools
    # Retrieves recent website visitor sessions from pixel tracking.
    class GetVisitorSessions < BaseTool
      def self.definition
        {
          name: "get_visitor_sessions",
          description: "Get recent website visitor sessions from the pixel tracking system (prospecting data).",
          parameters: { type: "object", properties: {
            since: { type: "string", format: "date", description: "Show sessions since this date (default: 7 days ago)" },
            limit: { type: "integer", description: "Max results (default: 20)" }
          } }
        }
      end

      def call(input)
        sessions = workspace.visitor_sessions
        sessions = sessions.where("created_at >= ?", input["since"] || 7.days.ago)
        sessions = sessions.limit(input["limit"] || 20).order(created_at: :desc)
        {
          sessions: sessions.map { |s|
            { id: s.id, visitor_id: s.visitor_id, company_name: s.company_name,
              company_domain: s.company_domain, page_views_count: s.page_views_count,
              duration_seconds: s.duration_seconds, referrer: s.referrer,
              country: s.country, created_at: s.created_at }
          },
          total: sessions.count
        }
      end
    end
  end
end
