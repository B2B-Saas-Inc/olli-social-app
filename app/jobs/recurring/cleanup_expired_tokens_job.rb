# frozen_string_literal: true

module Recurring
  class CleanupExpiredTokensJob < ApplicationJob
    queue_as :default

    def perform
      cleaned = {
        jwt_denylists: 0,
        expired_invitations: 0,
        stale_page_views: 0
      }

      # A revoked token only has to stay denylisted until it expires; after that
      # it is refused on its expiry alone.
      cleaned[:jwt_denylists] = JwtDenylist.where("exp < ?", Time.current).delete_all

      # Clean up expired invitations older than 30 days
      cleaned[:expired_invitations] = WorkspaceInvitation
                                      .expired
                                      .where("created_at < ?", 30.days.ago)
                                      .delete_all

      # Clean up page views older than 90 days to manage table size
      cleaned[:stale_page_views] = PageView
                                   .where("created_at < ?", 90.days.ago)
                                   .in_batches(of: 10_000)
                                   .delete_all

      Rails.logger.info(
        "[Cleanup] Removed: #{cleaned[:jwt_denylists]} JWT denylist entries, " \
        "#{cleaned[:expired_invitations]} expired invitations, " \
        "#{cleaned[:stale_page_views]} stale page views"
      )
    end
  end
end
