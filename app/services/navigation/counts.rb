# frozen_string_literal: true

module Navigation
  # The counts shown at the end of sidebar rows (spec 4.1). A count of zero is
  # shown as nothing, so callers can render the numbers as they come.
  class Counts
    # An amplification request stays open for this long after it is submitted.
    OPEN_REQUEST_WINDOW = 14.days

    def initialize(workspace:, user:)
      @workspace = workspace
      @user = user
    end

    def as_json(*)
      { drafts_unscheduled: drafts_unscheduled, amplification_open: amplification_open, approvals_waiting: approvals_waiting }
    end

    # Drafts waiting for this person's decision: their own agent drafts, and
    # for an admin every waiting draft.
    def approvals_waiting
      admin = @user.superadmin? || @user.workspace_memberships.find_by(workspace: @workspace, status: :active)&.role_admin?
      @workspace.drafts.awaiting_decision_by(@user, admin: admin).count
    end

    # The person's own drafts that have no publish time.
    def drafts_unscheduled
      @workspace.drafts.by_user(@user.id).unscheduled.count
    end

    # Recent requests from someone else that the person has not joined.
    def amplification_open
      joined = AmplificationParticipant.where(user_id: @user.id).select(:amplification_post_id)
      @workspace.amplification_posts
                .where(created_at: OPEN_REQUEST_WINDOW.ago..)
                .where.not(submitted_by_id: @user.id)
                .where.not(id: joined)
                .count
    end
  end
end
