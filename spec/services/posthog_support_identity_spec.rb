# frozen_string_literal: true

require "rails_helper"

RSpec.describe PosthogSupportIdentity do
  let(:user) { instance_double(User, id: "0199b9a4-1111-7000-8000-000000000001") }
  # Computed as PostHog verifies it: Python's hmac.new(secret, distinct_id, sha256).hexdigest()
  let(:expected_hash) { "a12c8372d90a9ff1367abd9810d7c090cad91db3daf6a6c2e3d9654b3f1511e6" }

  def with_secret(secret)
    stub_const("ENV", ENV.to_h.merge("POSTHOG_SUPPORT_IDENTITY_SECRET" => secret).compact)
  end

  it "signs the user's ID with the identity verification secret, in hex" do
    with_secret("test-identity-secret")

    expect(described_class.for(user)).to eq(distinct_id: user.id, identity_hash: expected_hash)
  end

  it "ignores whitespace pasted around the secret" do
    with_secret("  test-identity-secret\n")

    expect(described_class.for(user)[:identity_hash]).to eq(expected_hash)
  end

  [nil, "", "   "].each do |secret|
    it "gives no identity when the secret is #{secret.inspect}" do
      with_secret(secret)

      expect(described_class.for(user)).to be_nil
    end
  end
end
