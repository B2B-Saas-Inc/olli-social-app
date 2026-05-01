# frozen_string_literal: true

require "rails_helper"

RSpec.describe ApiKey, type: :model do
  let(:user) { create(:user) }

  describe ".generate_for" do
    it "creates a new ApiKey and returns the raw token" do
      result = ApiKey.generate_for(user, name: "CI Pipeline")

      expect(result[:api_key]).to be_a(ApiKey)
      expect(result[:api_key]).to be_persisted
      expect(result[:token]).to start_with("olli_sk_")
      expect(result[:token].length).to be > 20
    end

    it "stores a bcrypt digest, not the raw token" do
      result = ApiKey.generate_for(user, name: "CI Pipeline")

      expect(result[:api_key].token_digest).not_to eq(result[:token])
      expect(BCrypt::Password.new(result[:api_key].token_digest)).to eq(result[:token])
    end

    it "stores the token prefix for fast lookup" do
      result = ApiKey.generate_for(user, name: "CI Pipeline")

      expect(result[:api_key].token_prefix).to eq(result[:token][0, 16])
    end

    it "raises when user has 10 keys" do
      create_list(:api_key, 10, user: user)
      expect do
        ApiKey.generate_for(user, name: "One Too Many")
      end.to raise_error(ActiveRecord::RecordInvalid, /Maximum of 10/)
    end
  end

  describe ".authenticate" do
    let!(:result) { ApiKey.generate_for(user, name: "Test Key") }
    let(:raw_token) { result[:token] }

    it "returns the ApiKey for a valid token" do
      found = ApiKey.authenticate(raw_token)
      expect(found).to eq(result[:api_key])
    end

    it "returns nil for an invalid token" do
      expect(ApiKey.authenticate("olli_sk_notvalid")).to be_nil
    end

    it "returns nil for a non-API-key string" do
      expect(ApiKey.authenticate("some.jwt.token")).to be_nil
    end

    it "returns nil for nil" do
      expect(ApiKey.authenticate(nil)).to be_nil
    end
  end

  describe "validations" do
    it "requires a name" do
      key = build(:api_key, user: user, name: "")
      expect(key).not_to be_valid
      expect(key.errors[:name]).to be_present
    end
  end
end
