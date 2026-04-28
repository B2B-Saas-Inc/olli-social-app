# frozen_string_literal: true

require "rails_helper"

RSpec.describe Workspace, type: :model do
  describe "validations" do
    subject { build(:workspace) }

    it { is_expected.to validate_presence_of(:name) }
    it { is_expected.to validate_length_of(:name).is_at_least(2).is_at_most(100) }
    it { is_expected.to validate_presence_of(:slug) }
    it { is_expected.to validate_uniqueness_of(:slug).case_insensitive }
  end

  describe "associations" do
    it { is_expected.to belong_to(:owner).class_name("User") }
    it { is_expected.to have_many(:workspace_memberships).dependent(:destroy) }
    it { is_expected.to have_many(:members).through(:workspace_memberships) }
    it { is_expected.to have_many(:integrations).dependent(:destroy) }
    it { is_expected.to have_many(:drafts).dependent(:destroy) }
    it { is_expected.to have_many(:campaigns).dependent(:destroy) }
    it { is_expected.to have_many(:extension_tokens).dependent(:destroy) }
    it { is_expected.to have_many(:billing_events).dependent(:destroy) }
    it { is_expected.to have_many(:invoices).dependent(:destroy) }
    it { is_expected.to have_one(:workspace_subscription).dependent(:destroy) }
    it { is_expected.to have_one(:usage_quota).dependent(:destroy) }
  end

  describe "factory" do
    it "produces a valid workspace with owner membership" do
      workspace = create(:workspace)
      expect(workspace).to be_valid
      expect(workspace.owner).to be_present
      expect(workspace.workspace_memberships.count).to eq(1)
      expect(workspace.workspace_memberships.first.role_admin?).to be true
    end
  end

  describe "slug generation" do
    it "auto-generates a slug from the name on create" do
      workspace = create(:workspace, name: "My Test Workspace", slug: nil)
      expect(workspace.slug).to eq("my-test-workspace")
    end

    it "handles duplicate slugs by appending a counter" do
      create(:workspace, name: "Acme Corp")
      workspace2 = create(:workspace, name: "Acme Corp")
      expect(workspace2.slug).to match(/\Aacme-corp-\d+\z/)
    end
  end

  describe "#suspended? / #active?" do
    it "returns true when suspended_at is present" do
      workspace = build(:workspace, suspended_at: Time.current)
      expect(workspace.suspended?).to be true
      expect(workspace.active?).to be false
    end

    it "returns false when not suspended" do
      workspace = build(:workspace, suspended_at: nil)
      expect(workspace.suspended?).to be false
      expect(workspace.active?).to be true
    end
  end

  describe "#active_member_count" do
    it "counts only active memberships" do
      workspace = create(:workspace)
      member = create(:user)
      create(:workspace_membership, user: member, workspace: workspace, role: :member, status: :active)
      inactive_member = create(:user)
      create(:workspace_membership, user: inactive_member, workspace: workspace, role: :member, status: :inactive)

      # Owner (admin) + member = 2 active
      expect(workspace.active_member_count).to eq(2)
    end
  end

  describe "scopes" do
    it ".active returns non-suspended workspaces" do
      active = create(:workspace, suspended_at: nil)
      _suspended = create(:workspace, suspended_at: Time.current)

      expect(Workspace.active).to include(active)
      expect(Workspace.active.count).to eq(1)
    end

    it ".suspended returns suspended workspaces" do
      _active = create(:workspace, suspended_at: nil)
      suspended = create(:workspace, suspended_at: Time.current)

      expect(Workspace.suspended).to include(suspended)
      expect(Workspace.suspended.count).to eq(1)
    end
  end
end
