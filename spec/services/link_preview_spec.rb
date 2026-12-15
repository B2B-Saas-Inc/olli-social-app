# frozen_string_literal: true

require "rails_helper"

# The one reader for clips, extension clips and synced items (spec 11.3).
RSpec.describe LinkPreview do
  let(:page_url) { "https://news.example/story?utm_source=x" }
  let(:html) do
    <<~HTML
      <html><head>
        <title>Fallback title</title>
        <meta property="og:title" content="  The   story ">
        <meta property="og:description" content="What happened.">
        <meta property="og:site_name" content="News Example">
        <meta property="og:image" content="/pictures/cover.png">
        <meta property="og:image:alt" content="A chart of weekly reach">
        <link rel="canonical" href="https://news.example/story">
      </head><body></body></html>
    HTML
  end

  def resolve(host, address)
    allow(Addrinfo).to receive(:getaddrinfo).with(host, 443, :INET, :STREAM).and_return([Addrinfo.ip(address)])
  end

  before do
    allow(Addrinfo).to receive(:getaddrinfo).and_call_original
    resolve("news.example", "93.184.216.34")
  end

  it "reads the title, description, site name, canonical address and picture" do
    stub_request(:get, page_url).to_return(body: html, headers: { "Content-Type" => "text/html; charset=utf-8" })

    result = described_class.new.read(page_url)

    expect(result.to_h).to include(title: "The story", description: "What happened.", site_name: "News Example",
                                   canonical_url: "https://news.example/story",
                                   image_url: "https://news.example/pictures/cover.png", image_alt: "A chart of weekly reach")
  end

  it "falls back to the page title and the host" do
    stub_request(:get, page_url).to_return(body: "<title>Only a title</title>", headers: { "Content-Type" => "text/html" })

    result = described_class.new.read(page_url)

    expect(result.title).to eq("Only a title")
    expect(result.site_name).to eq("news.example")
    expect(result.image_url).to be_nil
  end

  it "refuses private, loopback, link-local and metadata addresses, also after a redirect" do
    stub_request(:get, page_url).to_return(status: 302, headers: { "Location" => "http://169.254.169.254/latest/meta-data/" })
    expect { described_class.new.read(page_url) }.to raise_error(PublicWebFetch::Unavailable)
    expect(a_request(:get, "http://169.254.169.254/latest/meta-data/")).not_to have_been_made

    %w[10.0.0.5 127.0.0.1 192.168.1.1 172.16.0.1 169.254.169.254 100.64.0.1].each do |address|
      resolve("news.example", address)
      expect { described_class.new.read(page_url) }.to raise_error(PublicWebFetch::Unavailable), address
    end
  end

  it "refuses addresses that are not web addresses" do
    ["file:///etc/passwd", "ftp://news.example/a", "javascript:alert(1)", "http://", "news.example/story"].each do |url|
      expect { described_class.new.read(url) }.to raise_error(PublicWebFetch::Unavailable), url
    end
  end

  it "refuses a page larger than 2 MB and anything that is not a page" do
    stub_request(:get, page_url).to_return(body: "a" * (2.megabytes + 1), headers: { "Content-Type" => "text/html" })
    expect { described_class.new.read(page_url) }.to raise_error(PublicWebFetch::Unavailable)

    stub_request(:get, page_url).to_return(body: "{}", headers: { "Content-Type" => "application/json" })
    expect { described_class.new.read(page_url) }.to raise_error(PublicWebFetch::Unavailable)
  end

  it "refuses a picture that is not a jpeg, png, webp or gif" do
    resolve("cdn.example", "93.184.216.34")
    allow(Assets::LinkPreviewJob).to receive(:vips?).and_return(true)
    stub_request(:get, "https://cdn.example/a.svg").to_return(body: "<svg/>", headers: { "Content-Type" => "image/svg+xml" })

    expect { described_class.new.pictures("https://cdn.example/a.svg") }.to raise_error(PublicWebFetch::Unavailable)
  end

  it "keeps only web addresses from metadata the extension read" do
    result = described_class.new.from_page_metadata("https://news.example/a",
                                                    title: "Seen in the browser", image_url: "javascript:x",
                                                    canonical_url: "/a")

    expect(result.title).to eq("Seen in the browser")
    expect(result.image_url).to be_nil
    expect(result.canonical_url).to eq("https://news.example/a")
  end
end
