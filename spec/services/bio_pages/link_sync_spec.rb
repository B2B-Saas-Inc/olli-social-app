# frozen_string_literal: true

require "rails_helper"

RSpec.describe BioPages::LinkSync, :bio_pages, :short_links do
  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:page) { create(:bio_page, workspace: workspace, status: :published) }
  let!(:link) { create(:bio_item, bio_page: page, workspace: workspace, title: "Upcoming Events", url: "https://example.com/events") }

  # What a page made before it had a host looks like: links with no short link.
  def lose_short_links = ShortLink.where(bio_item_id: link.id).delete_all

  it "gives a link that has none its short link, so the page shows it", :aggregate_failures do
    lose_short_links
    expect(BioPages::Renderer.new(page.reload).call.html).not_to include("Upcoming Events")

    described_class.backfill

    expect(ShortLink.where(bio_item_id: link.id, host: page.host, disabled_at: nil).count).to eq(1)
    expect(BioPages::Renderer.new(page.reload).call.html).to include("Upcoming Events")
  end

  it "does nothing twice" do
    described_class.backfill

    expect { described_class.backfill }.not_to change(ShortLink, :count)
  end

  it "carries on past a page it can't repair", :aggregate_failures do
    other = create(:bio_page, workspace: create(:workspace), status: :published)
    other_link = create(:bio_item, bio_page: other, workspace: other.workspace, title: "Other", url: "https://example.com/other")
    lose_short_links
    ShortLink.where(bio_item_id: other_link.id).delete_all
    allow(described_class).to receive(:new).and_wrap_original do |original, candidate|
      raise "boom" if candidate.id == page.id

      original.call(candidate)
    end

    described_class.backfill

    expect(ShortLink.where(bio_item_id: other_link.id)).to exist
    expect(ShortLink.where(bio_item_id: link.id)).not_to exist
  end
end
