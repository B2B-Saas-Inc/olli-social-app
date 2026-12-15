# frozen_string_literal: true

require "rails_helper"

RSpec.describe "A post's own UTM values", :short_links do
  let(:workspace) { create(:workspace) }
  let(:member) { member_of(workspace) }
  let(:base) { "/v1/workspaces/#{workspace.slug}" }
  let(:utm) { { utm_campaign: { value: "launch-week", override: true }, utm_nope: { value: "x" } } }

  it "keeps them on a scheduled post, from any member" do
    account = create(:social_account, workspace: workspace, user: member, platform_name: "linkedin")

    post "#{base}/social_posts", headers: auth_headers_for(member), as: :json,
                                 params: { social_account_ids: [account.id], content: "https://example.com",
                                           scheduled_for: 1.day.from_now.iso8601, link_settings: { skip: [], utm: utm } }

    expect(response).to have_http_status(:created)
    expect(CalendarEvent.sole.link_settings)
      .to eq("shorten" => true, "skip" => [], "utm" => { "utm_campaign" => { "value" => "launch-week", "override" => true } })
  end

  it "keeps them on a draft" do
    post "#{base}/drafts", headers: auth_headers_for(member), as: :json,
                           params: { draft: { content: "https://example.com", link_settings: { utm: utm } } }

    expect(response).to have_http_status(:created)
    expect(Draft.sole.link_settings["utm"]).to eq("utm_campaign" => { "value" => "launch-week", "override" => true })
  end

  it "refuses unknown fields" do
    post "#{base}/drafts", headers: auth_headers_for(member), as: :json,
                           params: { draft: { content: "x", link_settings: { utm: { utm_term: { value: "{secret}" } } } } }

    expect(response).to have_http_status(:unprocessable_content)
  end
end
