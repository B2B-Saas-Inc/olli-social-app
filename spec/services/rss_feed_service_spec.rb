# frozen_string_literal: true

require "rails_helper"

RSpec.describe RssFeedService do
  let(:service) { described_class.new(RssFeed.new(url: "https://blog.example/feed")) }

  def entries(xml)
    service.send(:parse_feed, xml).entries.map { |entry| service.send(:build_item_hash, entry) }
  end

  it "keeps each item's author from <author>, <dc:creator> or Atom's <author><name>" do
    rss = <<~XML
      <rss version="2.0" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:media="http://search.yahoo.com/mrss/">
        <channel><title>Blog</title>
          <item><title>One</title><link>https://blog.example/1</link><author>ann@blog.example (Ann Lee)</author>
            <media:content url="https://cdn.example/1.jpg" medium="image"/></item>
          <item><title>Two</title><link>https://blog.example/2</link><dc:creator>Bo Chen</dc:creator></item>
          <item><title>Three</title><link>https://blog.example/3</link></item>
        </channel>
      </rss>
    XML
    atom = <<~XML
      <feed xmlns="http://www.w3.org/2005/Atom"><title>Blog</title>
        <entry><title>Four</title><id>4</id><link href="https://blog.example/4"/><author><name>Dee Rao</name></author></entry>
      </feed>
    XML

    expect(entries(rss).pluck(:author)).to eq(["Ann Lee", "Bo Chen", nil])
    expect(entries(rss).first[:og_image_url]).to eq("https://cdn.example/1.jpg")
    expect(entries(atom).pluck(:author)).to eq(["Dee Rao"])
  end
end
