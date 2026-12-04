# frozen_string_literal: true

require "rails_helper"

# Both workspace channels let in only people who may act in the workspace.
[ActivityFeedChannel, NotificationChannel].each do |channel|
  RSpec.describe channel, type: :channel do
    let(:workspace) { create(:workspace) }
    let(:user) { create(:user) }

    def subscribe_as(member, status: nil)
      create(:workspace_membership, user: member, workspace: workspace, status: status) if status
      stub_connection current_user: member
      subscribe(workspace_id: workspace.id)
    end

    it "streams to an active member" do
      subscribe_as(user, status: :active)

      expect(subscription).to be_confirmed
      expect(subscription.streams.sole).to include(workspace.id)
    end

    %i[inactive pending].each do |status|
      it "rejects a member whose membership is #{status}" do
        subscribe_as(user, status: status)

        expect(subscription).to be_rejected
      end
    end

    it "rejects someone with no membership" do
      subscribe_as(user)

      expect(subscription).to be_rejected
    end

    it "keeps streaming to a superadmin whose membership is inactive" do
      subscribe_as(create(:user, :superadmin), status: :inactive)

      expect(subscription).to be_confirmed
    end
  end
end
