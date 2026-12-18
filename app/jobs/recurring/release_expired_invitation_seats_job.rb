# frozen_string_literal: true

module Recurring
  # A pending invitation holds a seat until it expires. Once it has, the seat
  # is released for each workspace whose invitations ran out since the last run.
  class ReleaseExpiredInvitationSeatsJob < ApplicationJob
    queue_as :low_priority

    LOOKBACK = 25.hours

    def perform
      WorkspaceInvitation.where(accepted_at: nil, expires_at: LOOKBACK.ago..Time.current)
                         .distinct.pluck(:workspace_id)
                         .each { |workspace_id| ReleaseSeatsJob.perform_later(workspace_id) }
    end
  end
end
