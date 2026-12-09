# frozen_string_literal: true

require "rails_helper"

RSpec.describe Recurring::AnalyticsPruneJob do
  it "deletes clicks and views older than 180 days and keeps the rest", :aggregate_failures do
    link = create(:short_link)
    page = create(:bio_page)
    ShortLinkClick.insert_all!([{ short_link_id: link.id, workspace_id: link.workspace_id, clicked_at: 181.days.ago, network: "x" },
                                { short_link_id: link.id, workspace_id: link.workspace_id, clicked_at: 179.days.ago, network: "x" }])
    BioPageView.insert_all!([{ bio_page_id: page.id, workspace_id: page.workspace_id, viewed_at: 181.days.ago },
                             { bio_page_id: page.id, workspace_id: page.workspace_id, viewed_at: 1.day.ago }])

    described_class.perform_now

    expect(ShortLinkClick.count).to eq(1)
    expect(BioPageView.count).to eq(1)
  end
end
