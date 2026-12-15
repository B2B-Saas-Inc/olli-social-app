# frozen_string_literal: true

require "rails_helper"

RSpec.describe BrandFonts::GoogleFiles do
  let(:ttf) { Rails.root.join("spec/fixtures/files/brand_font.ttf").binread }
  let(:css) do
    <<~CSS
      @font-face {
        font-family: 'Lora';
        font-style: normal;
        font-weight: 400;
        src: url(https://fonts.gstatic.com/s/lora/v1/regular.ttf) format('truetype');
      }
      @font-face {
        font-family: 'Lora';
        font-style: italic;
        font-weight: 700;
        src: url(https://fonts.gstatic.com/s/lora/v1/bold-italic.ttf) format('truetype');
      }
      @font-face {
        font-family: 'Lora';
        font-style: normal;
        font-weight: 700;
        src: url(https://elsewhere.example/bold.ttf) format('truetype');
      }
    CSS
  end

  before do
    stub_request(:get, %r{\Ahttps://fonts\.googleapis\.com/css2}).to_return(status: 200, body: css)
    stub_request(:get, %r{\Ahttps://fonts\.gstatic\.com/}).to_return(status: 200, body: ttf)
  end

  it "keeps a copy of each face from Google's own file host only", :aggregate_failures do
    described_class.fetch!("lora")

    files = GoogleFontFile.of_family("Lora")
    expect(files.map { |f| [f.style, f.weight] }).to eq([["italic", 700], ["normal", 400]])
    expect(files.first.file.download).to eq(ttf)
    expect(WebMock).not_to have_requested(:get, "https://elsewhere.example/bold.ttf")
  end

  it "asks Google for the family's weights and italics, as a plain client" do
    described_class.fetch!("Lora")

    expect(WebMock).to(have_requested(:get, %r{fonts\.googleapis\.com/css2})
      .with(query: { "family" => "Lora:ital,wght@0,400;0,500;0,600;0,700;1,400;1,700" },
            headers: { "User-Agent" => described_class::USER_AGENT }))
  end

  it "asks again without italics when Google refuses them" do
    stub_request(:get, %r{\Ahttps://fonts\.googleapis\.com/css2}).with(query: hash_including("family" => /,1,/))
                                                                 .to_return(status: 400, body: "")
    described_class.fetch!("Lora")

    expect(GoogleFontFile.of_family("Lora").count).to eq(2)
  end

  it "doesn't fetch a face it already has, or a family Google doesn't have", :aggregate_failures do
    described_class.fetch!("Lora")
    described_class.fetch!("Lora")
    described_class.fetch!("Not A Real Font 123")

    expect(WebMock).to have_requested(:get, %r{fonts\.gstatic\.com/}).twice
    expect(GoogleFontFile.count).to eq(2)
  end

  it "keeps nothing that isn't a TrueType file" do
    stub_request(:get, %r{\Ahttps://fonts\.gstatic\.com/}).to_return(status: 200, body: "<html>")

    expect(described_class.fetch!("Lora")).to be_empty
  end

  it "queues a fetch only for a Google family it doesn't have yet" do
    lora = GoogleFontFile.new(family: "Lora", weight: 400, style: "normal")
    lora.file.attach(io: StringIO.new(ttf), filename: "lora.ttf", content_type: "font/ttf")
    lora.save!

    expect do
      described_class.prepare_later([{ "family" => "Lora", "source" => "google" },
                                     { "family" => "Acme", "source" => "upload" },
                                     { "family" => "Oswald", "source" => "google" }])
    end.to have_enqueued_job(BrandFonts::GoogleFilesJob).with("Oswald").exactly(:once)
  end
end
