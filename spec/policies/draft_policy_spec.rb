# frozen_string_literal: true

require "rails_helper"

RSpec.describe DraftPolicy, type: :policy do
  subject { described_class.new(user, draft) }

  let(:workspace) { create(:workspace) }
  let(:draft_owner) { create(:user) }
  let(:draft) { create(:draft, workspace: workspace, user: draft_owner) }

  before do
    create(:workspace_membership, user: draft_owner, workspace: workspace, role: :member, status: :active)
  end

  context "when user is a workspace member (not the draft owner)" do
    let(:user) { create(:user) }

    before do
      create(:workspace_membership, user: user, workspace: workspace, role: :member, status: :active)
    end

    it { is_expected.to permit_action(:index) }
    it { is_expected.to permit_action(:show) }
    it { is_expected.to permit_action(:create) }
    it { is_expected.not_to permit_action(:update) }
    it { is_expected.not_to permit_action(:destroy) }
    it { is_expected.to permit_action(:publish_now) }
    it { is_expected.to permit_action(:schedule) }
  end

  context "when user is the draft owner" do
    let(:user) { draft_owner }

    it { is_expected.to permit_action(:index) }
    it { is_expected.to permit_action(:show) }
    it { is_expected.to permit_action(:create) }
    it { is_expected.to permit_action(:update) }
    it { is_expected.to permit_action(:destroy) }
    it { is_expected.to permit_action(:publish_now) }
    it { is_expected.to permit_action(:schedule) }
  end

  context "when user is a workspace admin" do
    let(:user) { create(:user) }

    before do
      create(:workspace_membership, user: user, workspace: workspace, role: :admin, status: :active)
    end

    it { is_expected.to permit_action(:update) }
    it { is_expected.to permit_action(:destroy) }
    it { is_expected.to permit_action(:publish_now) }
    it { is_expected.to permit_action(:schedule) }
  end

  context "when user has no workspace membership" do
    let(:user) { create(:user) }

    it { is_expected.not_to permit_action(:publish_now) }
    it { is_expected.not_to permit_action(:schedule) }
  end

  context "when user is a superadmin without workspace membership" do
    let(:user) { create(:user, :superadmin) }

    # superadmin? bypasses admin? check but member_or_above? requires membership
    it { is_expected.not_to permit_action(:publish_now) }
    it { is_expected.not_to permit_action(:schedule) }
  end
end
