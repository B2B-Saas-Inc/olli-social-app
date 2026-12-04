# frozen_string_literal: true

require "rails_helper"

RSpec.describe WorkspaceInvitation do
  describe "#accept!" do
    let(:workspace) { create(:workspace) }
    let(:invitation) do
      workspace.workspace_invitations.create!(email: "invitee@example.com", inviter: workspace.owner)
    end

    # A workspace without a plan has the Free plan's single seat.
    before { put_on_plan(workspace, "team") }

    it "is single use even for a copy loaded before the first acceptance" do
      stale_copy = described_class.find(invitation.id)

      expect(invitation.accept!(create(:user))).to be(true)
      expect(stale_copy.accept!(create(:user))).to be(false)
      expect(workspace.workspace_memberships.count).to eq(2)
    end
  end
end
