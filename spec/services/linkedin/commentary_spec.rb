# frozen_string_literal: true

require "rails_helper"

RSpec.describe Linkedin::Commentary do
  describe ".plain" do
    it "shows a company page tag as its name" do
      text = "@[Haus](urn:li:organization:87085940) has hired its first Chief Revenue Officer"

      expect(described_class.plain(text)).to eq("Haus has hired its first Chief Revenue Officer")
    end

    it "shows a person tag as their name, without the escapes in it" do
      expect(described_class.plain("Thanks @[Ann \\(CMO\\)](urn:li:person:abc123)!")).to eq("Thanks Ann (CMO)!")
    end

    it "shows a hashtag template as a hashtag" do
      expect(described_class.plain("Read more {hashtag|\\#|Marketing} today")).to eq("Read more #Marketing today")
    end

    it "drops the backslashes LinkedIn puts before reserved characters" do
      expect(described_class.plain("Spend \\(USD\\) up 12\\% \\- see \\_notes\\_")).to eq("Spend (USD) up 12\\% \\- see _notes_")
    end

    it "leaves Olli's own mention tokens and plain text alone" do
      token = "@[Ann](mention:0b9f5fab-b340-41eb-a90b-f59beb215823)"

      expect(described_class.plain("#{token} and (plain) #tags")).to eq("#{token} and (plain) #tags")
    end

    it "keeps nil as nil" do
      expect(described_class.plain(nil)).to be_nil
    end
  end
end
