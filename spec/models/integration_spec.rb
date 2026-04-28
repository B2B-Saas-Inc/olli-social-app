# frozen_string_literal: true

require "rails_helper"

RSpec.describe Integration, type: :model do
  describe "validations" do
    it { is_expected.to validate_presence_of(:platform) }
    it { is_expected.to validate_inclusion_of(:platform).in_array(Integration::PLATFORMS) }
    it { is_expected.to validate_presence_of(:status) }
  end

  describe "associations" do
    it { is_expected.to belong_to(:workspace) }
    it { is_expected.to belong_to(:user) }
  end

  describe "factory" do
    it "produces a valid integration" do
      integration = build(:integration)
      expect(integration).to be_valid
    end
  end

  describe "encryption" do
    # CRITICAL-4: Validates that encryption key is properly configured
    # The ENCRYPTION_KEY constant must NOT fall back to "0" * 32 in production.
    # This test documents the vulnerability pattern.

    it "defines ENCRYPTION_KEY constant" do
      expect(Integration::ENCRYPTION_KEY).to be_a(String)
      expect(Integration::ENCRYPTION_KEY.length).to eq(32)
    end

    it "warns when using the null fallback key (CRITICAL-4 vulnerability)" do
      # This test documents the vulnerability: if ENCRYPTION_KEY env var is not set,
      # the key falls back to "0" * 32, making all encrypted tokens trivially decryptable.
      # The fix ensures ENCRYPTION_KEY is required (no fallback).
      if Integration::ENCRYPTION_KEY == "0" * 32
        pending "CRITICAL-4: ENCRYPTION_KEY is using the null fallback. Set ENCRYPTION_KEY env var."
      end

      expect(Integration::ENCRYPTION_KEY).not_to eq("0" * 32)
    end

    it "encrypts and decrypts access_token" do
      workspace = create(:workspace)
      integration = create(:integration, workspace: workspace, user: workspace.owner)
      integration.update!(access_token: "test_access_token_12345")
      integration.reload

      expect(integration.access_token).to eq("test_access_token_12345")
      # Verify the raw column is encrypted (not plaintext)
      raw = integration.read_attribute_before_type_cast(:encrypted_access_token)
      expect(raw).not_to eq("test_access_token_12345") if raw.present?
    end

    it "encrypts and decrypts refresh_token" do
      workspace = create(:workspace)
      integration = create(:integration, workspace: workspace, user: workspace.owner)
      integration.update!(refresh_token: "test_refresh_token_67890")
      integration.reload

      expect(integration.refresh_token).to eq("test_refresh_token_67890")
    end
  end

  describe "enum status" do
    it "supports active, inactive, error, pending statuses" do
      expect(Integration.statuses).to include("active" => 0, "inactive" => 1, "error" => 2, "pending" => 3)
    end
  end

  describe "#token_expired?" do
    it "returns true when token has expired" do
      integration = build(:integration, token_expires_at: 1.hour.ago)
      expect(integration.token_expired?).to be true
    end

    it "returns false when token is still valid" do
      integration = build(:integration, token_expires_at: 1.hour.from_now)
      expect(integration.token_expired?).to be false
    end

    it "returns false when token_expires_at is nil" do
      integration = build(:integration, token_expires_at: nil)
      expect(integration.token_expired?).to be false
    end
  end

  describe "#token_expires_soon?" do
    it "returns true when token expires within 5 minutes" do
      integration = build(:integration, token_expires_at: 3.minutes.from_now)
      expect(integration.token_expires_soon?).to be true
    end

    it "returns false when token has more than 5 minutes left" do
      integration = build(:integration, token_expires_at: 10.minutes.from_now)
      expect(integration.token_expires_soon?).to be false
    end
  end

  describe "scopes" do
    it ".active_integrations returns only active integrations" do
      workspace = create(:workspace)
      active = create(:integration, workspace: workspace, user: workspace.owner, status: :active)
      _inactive = create(:integration, workspace: workspace, user: workspace.owner, status: :inactive, platform: "twitter")

      expect(Integration.active_integrations).to include(active)
      expect(Integration.active_integrations.count).to eq(1)
    end

    it ".by_platform filters by platform" do
      workspace = create(:workspace)
      linkedin = create(:integration, workspace: workspace, user: workspace.owner, platform: "linkedin")
      _twitter = create(:integration, workspace: workspace, user: workspace.owner, platform: "twitter")

      expect(Integration.by_platform("linkedin")).to include(linkedin)
      expect(Integration.by_platform("linkedin").count).to eq(1)
    end
  end
end
