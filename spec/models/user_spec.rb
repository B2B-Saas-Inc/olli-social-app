# frozen_string_literal: true

require "rails_helper"

RSpec.describe User, type: :model do
  describe "validations" do
    subject { build(:user) }

    it { is_expected.to validate_presence_of(:email) }
    it { is_expected.to validate_uniqueness_of(:email).case_insensitive }
    it { is_expected.to validate_length_of(:display_name).is_at_most(100) }
  end

  describe "associations" do
    it { is_expected.to have_many(:workspace_memberships).dependent(:destroy) }
    it { is_expected.to have_many(:workspaces).through(:workspace_memberships) }
    it { is_expected.to have_many(:owned_workspaces).class_name("Workspace").dependent(:restrict_with_error) }
    it { is_expected.to have_many(:oauth_tokens).dependent(:destroy) }
    it { is_expected.to have_many(:api_keys).dependent(:destroy) }
    it { is_expected.to have_many(:integrations).dependent(:destroy) }
    it { is_expected.to have_many(:drafts).dependent(:destroy) }
    it { is_expected.to have_many(:extension_tokens).dependent(:destroy) }
    it { is_expected.to have_many(:notifications).dependent(:destroy) }
    it { is_expected.to have_many(:support_tickets).dependent(:destroy) }
  end

  describe "factory" do
    it "produces a valid user" do
      user = build(:user)
      expect(user).to be_valid
    end

    it "produces a valid superadmin" do
      user = build(:user, :superadmin)
      expect(user).to be_valid
      expect(user.superadmin).to be true
    end
  end

  describe "#admin_of?" do
    it "returns true when user is an active admin of the workspace" do
      workspace = create(:workspace)
      user = workspace.owner

      expect(user.admin_of?(workspace)).to be true
    end

    it "returns false when user is a regular member" do
      workspace = create(:workspace)
      member = create(:user)
      create(:workspace_membership, user: member, workspace: workspace, role: :member, status: :active)

      expect(member.admin_of?(workspace)).to be false
    end

    it "returns false when user has no membership" do
      workspace = create(:workspace)
      outsider = create(:user)

      expect(outsider.admin_of?(workspace)).to be false
    end
  end

  describe "#member_of?" do
    it "returns true for active members" do
      workspace = create(:workspace)
      member = create(:user)
      create(:workspace_membership, user: member, workspace: workspace, role: :member, status: :active)

      expect(member.member_of?(workspace)).to be true
    end

    it "returns false for inactive members" do
      workspace = create(:workspace)
      member = create(:user)
      create(:workspace_membership, user: member, workspace: workspace, role: :member, status: :inactive)

      expect(member.member_of?(workspace)).to be false
    end
  end

  describe "#role_in" do
    it "returns the role for a workspace" do
      workspace = create(:workspace)
      member = create(:user)
      create(:workspace_membership, user: member, workspace: workspace, role: :member, status: :active)

      expect(member.role_in(workspace)).to eq("member")
    end

    it "returns nil when not a member" do
      workspace = create(:workspace)
      outsider = create(:user)

      expect(outsider.role_in(workspace)).to be_nil
    end
  end

  describe "#full_name" do
    it "returns display_name when present" do
      user = build(:user, display_name: "John Doe")
      expect(user.full_name).to eq("John Doe")
    end

    it "returns email prefix when display_name is blank" do
      user = build(:user, display_name: nil, email: "john@example.com")
      expect(user.full_name).to eq("john")
    end
  end

  describe "scopes" do
    it ".superadmins returns only superadmin users" do
      admin = create(:user, :superadmin)
      _regular = create(:user)

      expect(User.superadmins).to include(admin)
      expect(User.superadmins.count).to eq(1)
    end

    it ".confirmed returns only confirmed users" do
      confirmed = create(:user, confirmed_at: Time.current)
      _unconfirmed = create(:user, confirmed_at: nil)

      expect(User.confirmed).to include(confirmed)
      expect(User.confirmed.count).to eq(1)
    end
  end
end
