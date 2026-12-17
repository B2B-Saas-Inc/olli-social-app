# frozen_string_literal: true

require "rails_helper"

RSpec.describe Posting::Holidays do
  def holidays(zone) = described_class.new(build(:workspace, time_zone: zone))

  it "finds the country from the time zone", :aggregate_failures do
    expect(holidays("America/Chicago").country).to eq("US")
    expect(holidays("Europe/London").country).to eq("GB")
    expect(holidays("UTC").country).to be_nil
  end

  it "lists the country's public holidays" do
    days = holidays("America/Chicago").between(Date.new(2026, 12, 20), Date.new(2027, 1, 3))
    expect(days).to eq(Date.new(2026, 12, 25) => "Christmas Day", Date.new(2027, 1, 1) => "New Year's Day")
  end

  it "has none without a country" do
    expect(holidays("UTC").between(Date.new(2026, 12, 20), Date.new(2027, 1, 3))).to eq({})
  end
end
