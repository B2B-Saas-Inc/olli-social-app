# frozen_string_literal: true

require "rails_helper"

RSpec.describe Youtube::OAuthService do
  it "offers private uploads only until the project-wide audit flag is on" do
    stub_const("ENV", ENV.to_h.except("YOUTUBE_PUBLIC_UPLOADS_APPROVED"))
    expect(described_class.visibilities).to eq(["private"])

    stub_const("ENV", ENV.to_h.merge("YOUTUBE_PUBLIC_UPLOADS_APPROVED" => "true"))
    expect(described_class.visibilities).to eq(%w[private unlisted public])
  end
end
