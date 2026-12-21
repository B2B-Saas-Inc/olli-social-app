# frozen_string_literal: true

require "rails_helper"

RSpec.describe VideoImport do
  let(:mp4) { "\x00\x00\x00\x18ftypmp42\x00\x00\x00\x00mp42isom".b }

  def fetch(url)
    Tempfile.create("import", binmode: true) { |sink| described_class.new.fetch(url, sink).then { |type| [type, sink.read] } }
  end

  before { allow(Addrinfo).to receive(:getaddrinfo).and_return([instance_double(Addrinfo, ip_address: "93.184.216.34")]) }

  it "downloads a public video and returns its type from the bytes" do
    stub_request(:get, "https://cdn.example.com/m01.mp4").to_return(body: mp4, headers: { "Content-Type" => "application/octet-stream" })

    expect(fetch("https://cdn.example.com/m01.mp4")).to eq(["video/mp4", mp4])
  end

  it "refuses a response that is not a video, whatever its header says" do
    stub_request(:get, "https://cdn.example.com/a.mp4").to_return(body: "<html>", headers: { "Content-Type" => "video/mp4" })

    expect { fetch("https://cdn.example.com/a.mp4") }.to raise_error(PublicWebFetch::Unavailable)
  end

  it "refuses private addresses" do
    allow(Addrinfo).to receive(:getaddrinfo).and_return([instance_double(Addrinfo, ip_address: "10.0.0.5")])

    expect { fetch("https://internal.example.com/m01.mp4") }.to raise_error(PublicWebFetch::Unavailable)
  end
end
