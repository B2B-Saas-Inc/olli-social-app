# frozen_string_literal: true

require "rails_helper"

# The numbers at the end of the Drafts and Amplification rows (spec 4.1).
RSpec.describe "My sidebar counts", type: :request do
  let(:workspace) { create(:workspace) }
  let(:me) { member_of(workspace) }
  let(:colleague) { member_of(workspace) }

  def request_post(by:, created_at: Time.current)
    AmplificationPost.create!(workspace: workspace, submitted_by: by, platform: "linkedin",
                              original_post_id: "urn:li:share:#{SecureRandom.hex(4)}", created_at: created_at)
  end

  def counts
    get "/v1/workspaces/#{workspace.slug}/me/nav_counts", headers: auth_headers_for(me)
    expect(response).to have_http_status(:ok)
    response.parsed_body.dig("data", "attributes")
  end

  it "counts only my drafts that have no publish time" do
    create(:draft, workspace: workspace, user: me)
    create(:draft, workspace: workspace, user: me, scheduled_for: 1.day.from_now)
    create(:draft, workspace: workspace, user: colleague)

    expect(counts["drafts_unscheduled"]).to eq(1)
  end

  it "counts recent requests from others that I have not joined" do
    request_post(by: colleague)
    joined = request_post(by: colleague)
    AmplificationParticipant.create!(amplification_post: joined, user: me)
    request_post(by: me)
    request_post(by: colleague, created_at: 20.days.ago)

    expect(counts["amplification_open"]).to eq(1)
  end
end
