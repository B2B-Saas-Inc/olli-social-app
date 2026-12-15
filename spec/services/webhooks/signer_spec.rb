# frozen_string_literal: true

require "rails_helper"

RSpec.describe Webhooks::Signer do
  it "signs timestamp.request_id.body with HMAC-SHA256, hex, prefixed v1=" do
    signature = described_class.signature(secret: "whsec_abc", timestamp: "1700000000", request_id: "req-1", body: '{"a":1}')

    expected = OpenSSL::HMAC.hexdigest("SHA256", "whsec_abc", '1700000000.req-1.{"a":1}')
    expect(signature).to eq("v1=#{expected}")
  end

  it "changes when any part changes" do
    base = { secret: "s", timestamp: "1", request_id: "r", body: "b" }
    signatures = [base, base.merge(secret: "t"), base.merge(timestamp: "2"), base.merge(request_id: "q"), base.merge(body: "c")]
                 .map { |args| described_class.signature(**args) }

    expect(signatures.uniq.size).to eq(5)
  end
end
