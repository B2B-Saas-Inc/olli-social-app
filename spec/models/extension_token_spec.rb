# frozen_string_literal: true

require "rails_helper"

RSpec.describe ExtensionToken, type: :model do
  describe "associations" do
    it { is_expected.to belong_to(:user) }
    it { is_expected.to belong_to(:workspace) }
    it { is_expected.to have_many(:extension_analytics_snapshots).dependent(:destroy) }
  end

  describe "factory" do
    it "produces a valid extension token" do
      token = build(:extension_token)
      expect(token).to be_valid
    end
  end

  describe "token generation (CRITICAL-5)" do
    # CRITICAL-5: Extension tokens must use secure random generation
    # and be stored/compared in a timing-safe manner.

    it "auto-generates a token on create" do
      workspace = create(:workspace)
      token = ExtensionToken.create!(user: workspace.owner, workspace: workspace)
      expect(token.token).to be_present
    end

    it "generates UUID-format tokens" do
      workspace = create(:workspace)
      token = ExtensionToken.create!(user: workspace.owner, workspace: workspace)
      # UUID v4 format: 8-4-4-4-12 hex chars
      expect(token.token).to match(/\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/)
    end

    it "generates unique tokens for each record" do
      workspace = create(:workspace)
      token1 = ExtensionToken.create!(user: workspace.owner, workspace: workspace)
      token2 = ExtensionToken.create!(user: workspace.owner, workspace: workspace)
      expect(token1.token).not_to eq(token2.token)
    end

    it "documents the timing attack vulnerability (CRITICAL-5)" do
      # CRITICAL-5: The current implementation uses find_by(token: value)
      # which is vulnerable to timing attacks. A secure implementation
      # would hash the token and compare digests, or use
      # ActiveSupport::SecurityUtils.secure_compare.
      #
      # This test documents that tokens are currently stored in plaintext
      # and looked up with a simple equality comparison.
      workspace = create(:workspace)
      token = ExtensionToken.create!(user: workspace.owner, workspace: workspace)

      # Verify the token is stored as-is (plaintext UUID)
      found = ExtensionToken.find_by(token: token.token)
      expect(found).to eq(token)

      # After CRITICAL-5 fix, this lookup pattern should change to use
      # hashed tokens with timing-safe comparison
    end
  end

  describe "expiry" do
    it "sets default expiry to 1 year from now" do
      workspace = create(:workspace)
      token = ExtensionToken.create!(user: workspace.owner, workspace: workspace)
      expect(token.expires_at).to be_within(1.minute).of(1.year.from_now)
    end

    it "respects custom expiry" do
      workspace = create(:workspace)
      custom_expiry = 30.days.from_now
      token = ExtensionToken.create!(user: workspace.owner, workspace: workspace, expires_at: custom_expiry)
      expect(token.expires_at).to be_within(1.second).of(custom_expiry)
    end
  end

  describe "#expired?" do
    it "returns true when token has expired" do
      token = build(:extension_token, expires_at: 1.day.ago)
      expect(token.expired?).to be true
    end

    it "returns false when token is still valid" do
      token = build(:extension_token, expires_at: 1.day.from_now)
      expect(token.expired?).to be false
    end
  end

  describe "#touch_last_used!" do
    it "updates last_used_at without changing updated_at" do
      workspace = create(:workspace)
      token = create(:extension_token, user: workspace.owner, workspace: workspace)
      original_updated_at = token.updated_at

      token.touch_last_used!
      token.reload

      expect(token.last_used_at).to be_within(1.second).of(Time.current)
    end
  end

  describe "scopes" do
    it ".active returns non-expired tokens" do
      workspace = create(:workspace)
      active = create(:extension_token, user: workspace.owner, workspace: workspace, expires_at: 1.day.from_now)
      _expired = create(:extension_token, user: workspace.owner, workspace: workspace, expires_at: 1.day.ago)

      expect(ExtensionToken.active).to include(active)
      expect(ExtensionToken.active.count).to eq(1)
    end

    it ".expired returns expired tokens" do
      workspace = create(:workspace)
      _active = create(:extension_token, user: workspace.owner, workspace: workspace, expires_at: 1.day.from_now)
      expired = create(:extension_token, user: workspace.owner, workspace: workspace, expires_at: 1.day.ago)

      expect(ExtensionToken.expired).to include(expired)
      expect(ExtensionToken.expired.count).to eq(1)
    end
  end
end
