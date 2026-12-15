# frozen_string_literal: true

require "rails_helper"

RSpec.describe Social::Providers do
  it "enables YouTube, Bluesky and Threads from app credentials alone, with no account allowlist" do
    credentials = {
      "YOUTUBE_CLIENT_ID" => "id", "YOUTUBE_CLIENT_SECRET" => "secret", "YOUTUBE_REDIRECT_URI" => "https://api.test/youtube",
      "BLUESKY_CLIENT_ID" => "https://api.test/meta", "BLUESKY_REDIRECT_URI" => "https://api.test/bluesky",
      "THREADS_APP_ID" => "id", "THREADS_APP_SECRET" => "secret", "THREADS_REDIRECT_URI" => "https://api.test/threads"
    }
    allowlists = %w[YOUTUBE_PUBLISH_ACCOUNTS BLUESKY_PUBLISH_ACCOUNTS THREADS_PUBLISH_ACCOUNTS]
    stub_const("ENV", ENV.to_h.except(*allowlists).merge(credentials))

    expect(described_class.status).to include("youtube" => true, "bluesky" => true, "threads" => true)
  end
end
