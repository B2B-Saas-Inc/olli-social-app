# frozen_string_literal: true

require "rails_helper"

RSpec.describe Youtube::OAuthService do
  it "offers every visibility without any approval flag" do
    stub_const("ENV", ENV.to_h.except("YOUTUBE_PUBLIC_UPLOADS_APPROVED"))

    expect(described_class.visibilities).to eq(%w[private unlisted public])
  end
end
