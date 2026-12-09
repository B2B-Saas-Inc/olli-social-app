# frozen_string_literal: true

require "rails_helper"

RSpec.describe Studio::FeedImage do
  let(:workspace) { create(:workspace) }
  let(:feed) { workspace.rss_feeds.create!(url: "https://blog.example/feed", creator: workspace.owner) }
  let(:image_url) { "https://cdn.example/cover.png" }
  let(:item) do
    workspace.rss_feed_items.create!(rss_feed: feed, guid: "1", url: "https://blog.example/post", title: "Post",
                                     og_image_url: image_url)
  end
  let(:png) { Rails.root.join("spec/fixtures/files/studio_post.png").binread }

  before do
    allow(Addrinfo).to receive(:getaddrinfo).and_call_original
    allow(Addrinfo).to receive(:getaddrinfo).with("cdn.example", 443, :INET, :STREAM)
                                            .and_return([Addrinfo.ip("93.184.216.34")])
  end

  def serve(body, type: "image/png", **headers)
    stub_request(:get, image_url).to_return(body: body, headers: { "Content-Type" => type }.merge(headers))
  end

  it "fetches the item's picture once, re-encodes it and keeps it on the item" do
    serve(png)

    blob = described_class.new(item).blob

    expect(blob.content_type).to eq("image/jpeg")
    expect(blob.download).to start_with("\xFF\xD8".b)
    expect(item.reload.studio_image).to be_attached

    described_class.new(item).blob
    expect(a_request(:get, image_url)).to have_been_made.once
  end

  it "follows a relative image address from the item's page" do
    item.update!(og_image_url: "/cover.png")
    stub_request(:get, "https://blog.example/cover.png").to_return(body: png, headers: { "Content-Type" => "image/png" })
    allow(Addrinfo).to receive(:getaddrinfo).with("blog.example", 443, :INET, :STREAM)
                                            .and_return([Addrinfo.ip("93.184.216.34")])

    expect(described_class.new(item).blob.content_type).to eq("image/jpeg")
  end

  it "refuses addresses on private, loopback and metadata networks, also after a redirect" do
    stub_request(:get, image_url).to_return(status: 302, headers: { "Location" => "http://169.254.169.254/latest/meta-data/" })
    expect { described_class.new(item).blob }.to raise_error(described_class::Unavailable)
    expect(a_request(:get, "http://169.254.169.254/latest/meta-data/")).not_to have_been_made

    %w[10.0.0.5 127.0.0.1 192.168.1.1 172.16.0.1].each do |address|
      allow(Addrinfo).to receive(:getaddrinfo).with("cdn.example", 443, :INET, :STREAM)
                                              .and_return([Addrinfo.ip(address)])
      expect { described_class.new(item).blob }.to raise_error(described_class::Unavailable)
    end
    expect(item.reload.studio_image).not_to be_attached
  end

  it "accepts web addresses on their default port only" do
    item.update!(og_image_url: "https://cdn.example:8443/cover.png")
    expect { described_class.new(item).blob }.to raise_error(described_class::Unavailable)

    item.update!(og_image_url: "file:///etc/passwd")
    expect { described_class.new(item).blob }.to raise_error(described_class::Unavailable)
  end

  it "accepts pictures only, by declared type and by the bytes themselves" do
    serve(png, type: "text/html")
    expect { described_class.new(item).blob }.to raise_error(described_class::Unavailable)

    serve("<svg onload=alert(1)>", type: "image/png")
    expect { described_class.new(item).blob }.to raise_error(described_class::Unavailable)

    serve(png, type: "image/svg+xml")
    expect { described_class.new(item).blob }.to raise_error(described_class::Unavailable)
  end

  it "stops at the size cap, whether announced or not" do
    serve("x", "Content-Length" => (described_class::MAX_BYTES + 1).to_s)
    expect { described_class.new(item).blob }.to raise_error(described_class::Unavailable)

    serve("x" * (described_class::MAX_BYTES + 1))
    expect { described_class.new(item).blob }.to raise_error(described_class::Unavailable)
  end

  it "gives up after the time cap" do
    stub_request(:get, image_url).to_timeout
    expect { described_class.new(item).blob }.to raise_error(described_class::Unavailable)
  end

  it "does not try a failed picture again for a while" do
    allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
    stub_request(:get, image_url).to_return(status: 500)

    2.times { expect { described_class.new(item).blob }.to raise_error(described_class::Unavailable) }

    expect(a_request(:get, image_url)).to have_been_made.once
  end

  it "says so when the item has no picture" do
    item.update!(og_image_url: nil)
    expect { described_class.new(item).blob }.to raise_error(described_class::Unavailable, /no picture/)
  end
end
