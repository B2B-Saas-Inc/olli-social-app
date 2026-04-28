# frozen_string_literal: true

module Ai
  module AvatarTools
    # Lists active workspace team members with roles.
    class GetTeamMembers < BaseTool
      def self.definition
        {
          name: "get_team_members",
          description: "List workspace team members and their roles.",
          parameters: { type: "object", properties: {
            role: { type: "string", enum: %w[admin member], description: "Filter by workspace role" }
          } }
        }
      end

      def call(input)
        memberships = workspace.workspace_memberships.includes(:user).where(status: :active)
        memberships = memberships.where(role: input["role"]) if input["role"].present?
        {
          members: memberships.map { |m|
            { id: m.user.id, display_name: m.user.display_name || m.user.email,
              email: m.user.email, role: m.role, joined_at: m.created_at }
          },
          total: memberships.count
        }
      end
    end
  end
end
