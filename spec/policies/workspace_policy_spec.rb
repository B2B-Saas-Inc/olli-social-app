# frozen_string_literal: true

require "rails_helper"

RSpec.describe WorkspacePolicy, type: :policy do
  subject { described_class.new(user, workspace) }

  let(:workspace) { create(:workspace) }

  # index? and create? are always true regardless of membership
  context "when user has no workspace membership" do
    let(:user) { create(:user) }

    it { is_expected.to permit_action(:index) }
    it { is_expected.not_to permit_action(:show) }
    it { is_expected.to permit_action(:create) }
    it { is_expected.not_to permit_action(:update) }
    it { is_expected.not_to permit_action(:destroy) }
  end

  context "when user is a workspace member" do
    let(:user) { create(:user) }

    before { create(:workspace_membership, user: user, workspace: workspace, role: :member, status: :active) }

    it { is_expected.to permit_action(:index) }
    it { is_expected.to permit_action(:show) }
    it { is_expected.to permit_action(:create) }
    it { is_expected.not_to permit_action(:update) }
    it { is_expected.not_to permit_action(:destroy) }
  end

  context "when user is a workspace admin (not the owner)" do
    let(:user) { create(:user) }

    before { create(:workspace_membership, user: user, workspace: workspace, role: :admin, status: :active) }

    it { is_expected.to permit_action(:index) }
    it { is_expected.to permit_action(:show) }
    it { is_expected.to permit_action(:create) }
    it { is_expected.to permit_action(:update) }
    it { is_expected.not_to permit_action(:destroy) }
  end

  context "when user is the workspace owner" do
    # workspace factory auto-creates an admin membership for the owner
    let(:user) { workspace.owner }

    it { is_expected.to permit_action(:index) }
    it { is_expected.to permit_action(:show) }
    it { is_expected.to permit_action(:create) }
    it { is_expected.to permit_action(:update) }
    it { is_expected.to permit_action(:destroy) }
  end

  context "when user is a superadmin without workspace membership" do
    let(:user) { create(:user, :superadmin) }

    it { is_expected.to permit_action(:index) }
    # show? calls member_or_above? which requires an active membership record
    it { is_expected.not_to permit_action(:show) }
    it { is_expected.to permit_action(:create) }
    it { is_expected.to permit_action(:update) }
    it { is_expected.to permit_action(:destroy) }
  end

  context "when user has an inactive admin membership" do
    let(:user) { create(:user) }

    before { create(:workspace_membership, user: user, workspace: workspace, role: :admin, status: :inactive) }

    it { is_expected.not_to permit_action(:show) }
    it { is_expected.not_to permit_action(:update) }
    it { is_expected.not_to permit_action(:destroy) }
  end
end
