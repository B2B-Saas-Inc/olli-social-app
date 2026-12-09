# frozen_string_literal: true

require "rails_helper"

RSpec.describe Geo::Country do
  around do |example|
    previous = ENV.fetch("GEOIP_DATABASE_PATH", nil)
    described_class.reset!
    example.run
  ensure
    ENV["GEOIP_DATABASE_PATH"] = previous
    described_class.reset!
  end

  it "answers nil, and never raises, when the database file is missing", :aggregate_failures do
    ENV["GEOIP_DATABASE_PATH"] = "/nonexistent/country.mmdb"

    expect(described_class.available?).to be(false)
    expect(described_class.lookup("8.8.8.8")).to be_nil
    expect(described_class.lookup(nil)).to be_nil
  end

  it "answers nil for an unreadable file" do
    file = Tempfile.new(["country", ".mmdb"])
    file.write("not a database")
    file.close
    ENV["GEOIP_DATABASE_PATH"] = file.path

    expect(described_class.lookup("8.8.8.8")).to be_nil
  ensure
    file&.unlink
  end

  it "reads a country from a database, when one is there" do
    reader = instance_double(MaxMind::DB, get: { "country" => { "iso_code" => "gb" } })
    allow(File).to receive(:file?).and_call_original
    allow(File).to receive(:file?).with(described_class::DEFAULT_PATH).and_return(true)
    allow(MaxMind::DB).to receive(:new).and_return(reader)

    expect(described_class.lookup("81.2.69.160")).to eq("GB")
  end
end
