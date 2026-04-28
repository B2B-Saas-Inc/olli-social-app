# frozen_string_literal: true

class TeamMembership < ApplicationRecord
belongs_to :team
belongs_to :user

# Validations
validates :user_id, uniqueness: { scope: :team_id, message: "is already a member of this team" }

# Scopes
scope :for_team, ->(team_id) { where(team_id: team_id) }

# Delegate workspace for convenience
delegate :workspace, to: :team
end

