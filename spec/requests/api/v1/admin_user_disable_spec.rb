# frozen_string_literal: true

require "rails_helper"

# Disabling an account is how an admin cuts off access. It saved disabled_at and
# then failed on api_keys.revoked_at, a column that never existed. A revoked key
# is a deleted key, as it is when its owner revokes it.
RSpec.describe "Admin user disable", type: :request do
  let(:admin) { create(:user, :superadmin) }
  let(:user) { create(:user) }
  let!(:keys) { %w[MCP CI].map { |name| ApiKey.generate_for(user, name: name) } }
  let!(:others_key) { ApiKey.generate_for(create(:user), name: "Unrelated") }

  def disable(target = user)
    post "/v1/admin/users/#{target.id}/disable", headers: auth_headers_for(admin)
  end

  def enable
    post "/v1/admin/users/#{user.id}/enable", headers: auth_headers_for(admin)
  end

  def key_headers(key)
    { "X-API-Key" => key.fetch(:token) }
  end

  it "disables the account" do
    disable

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body["message"]).to eq("User account disabled.")
    expect(user.reload.disabled_at).to be_present
  end

  it "deletes the user's API keys and nobody else's" do
    disable

    expect(user.api_keys.reload).to be_empty
    expect(ApiKey.all).to contain_exactly(others_key.fetch(:api_key))
  end

  it "records which keys were revoked" do
    disable

    log = AdminAuditLog.find_by!(action: "disable_user", resource_id: user.id)
    expect(log.admin).to eq(admin)
    expect(log.metadata["email"]).to eq(user.email)
    expect(log.metadata["revoked_api_keys"]).to match_array(
      keys.map { |key| key.fetch(:api_key).slice(:id, :name, :token_prefix) }
    )
  end

  it "disables an account that has no API keys" do
    other = create(:user)

    disable(other)

    expect(response).to have_http_status(:ok)
    expect(other.reload.disabled_at).to be_present
    expect(AdminAuditLog.find_by!(action: "disable_user", resource_id: other.id).metadata["revoked_api_keys"]).to eq([])
  end

  it "keeps the keys revoked after the account is enabled again" do
    disable
    enable
    expect(user.reload.disabled_at).to be_nil

    keys.each do |key|
      expect(ApiKey.authenticate(key.fetch(:token))).to be_nil

      get "/v1/profile", headers: key_headers(key)
      expect(response).to have_http_status(:unauthorized)
    end
  end

  it "leaves the revoked keys out of the list, with nothing left to delete" do
    create(:workspace, owner: user) # deleting a key takes a workspace admin
    disable
    enable

    get "/v1/profile/api_keys", headers: auth_headers_for(user.reload)
    expect(response.parsed_body["data"]).to eq([])

    delete "/v1/profile/api_keys/#{keys.first.fetch(:api_key).id}", headers: auth_headers_for(user)
    expect(response).to have_http_status(:not_found)
  end

  it "leaves another user's key working" do
    disable

    get "/v1/profile", headers: key_headers(others_key)

    expect(response).to have_http_status(:ok)
  end

  it "refuses to disable your own account and keeps your keys" do
    own = ApiKey.generate_for(admin, name: "Admin")

    disable(admin)

    expect(response).to have_http_status(:forbidden)
    expect(admin.reload.disabled_at).to be_nil
    expect(ApiKey.authenticate(own.fetch(:token))).to be_present
  end

  describe "when a step fails" do
    def expect_nothing_changed
      expect(user.reload.disabled_at).to be_nil
      expect(user.api_keys.reload.size).to eq(2)
      expect(AdminAuditLog.where(action: "disable_user")).to be_empty
    end

    it "changes nothing if the keys cannot be revoked" do
      allow(User).to receive(:find).with(user.id).and_return(user)
      allow(user.api_keys).to receive(:destroy_all).and_raise(ActiveRecord::StatementInvalid, "boom")

      expect { disable }.to raise_error(ActiveRecord::StatementInvalid)
      expect_nothing_changed
    end

    it "changes nothing if the audit log cannot be written" do
      allow(AdminAuditLog).to receive(:create!).and_raise(ActiveRecord::StatementInvalid, "boom")

      expect { disable }.to raise_error(ActiveRecord::StatementInvalid)
      expect_nothing_changed
    end
  end
end
