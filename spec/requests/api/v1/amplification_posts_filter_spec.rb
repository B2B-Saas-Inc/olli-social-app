# frozen_string_literal: true

require "rails_helper"

# The amplification page's "My Submissions" and "Joined" tabs send ?filter=mine|joined.
RSpec.describe "Amplification post list filters", type: :request do
  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:me) { member_of(workspace) }
  let(:teammate) { member_of(workspace) }
  let(:headers) { auth_headers_for(me) }

  let!(:mine) { submit(by: me, platform: "linkedin") }
  let!(:mine_on_twitter) { submit(by: me, platform: "twitter") }
  let!(:joined) { submit(by: teammate, platform: "linkedin", participants: [me, teammate, workspace.owner]) }
  let!(:untouched) { submit(by: teammate, platform: "twitter", participants: [teammate]) }

  def member_of(target)
    create(:user).tap { |user| create(:workspace_membership, user: user, workspace: target) }
  end

  def submit(by:, platform:, participants: [], target: workspace)
    post_record = AmplificationPost.create!(workspace: target, submitted_by: by, platform: platform,
                                            original_post_id: SecureRandom.uuid)
    participants.each { |user| post_record.amplification_participants.create!(user: user) }
    post_record
  end

  def list(query = {})
    get "/v1/workspaces/#{workspace.slug}/amplification_posts", params: query, headers: headers
    expect(response).to have_http_status(:ok)
    response.parsed_body
  end

  def listed(query = {})
    list(query)["data"].pluck("id")
  end

  it "returns every post in the workspace without a filter" do
    expect(listed).to contain_exactly(mine.id, mine_on_twitter.id, joined.id, untouched.id)
  end

  it "treats filter=all and unknown values as no filter" do
    expect(listed(filter: "all").size).to eq(4)
    expect(listed(filter: "bogus").size).to eq(4)
    expect(listed(filter: ["mine"]).size).to eq(4)
  end

  it "returns only the caller's submissions for filter=mine, newest first" do
    expect(listed(filter: "mine")).to eq([mine_on_twitter.id, mine.id])
  end

  it "returns only the posts the caller joined for filter=joined" do
    expect(listed(filter: "joined")).to eq([joined.id])
  end

  it "lists everyone who joined a post, not only the caller" do
    attributes = list(filter: "joined")["data"].sole["attributes"]

    expect(attributes["participant_count"]).to eq(3)
    expect(attributes["participants"].pluck("id")).to contain_exactly(me.id, teammate.id, workspace.owner.id)
    expect(attributes["current_user_participated"]).to be(true)
  end

  it "counts only the filtered posts in the pagination metadata" do
    body = list(filter: "mine", per_page: 1)

    expect(body["data"].size).to eq(1)
    expect(body["meta"]).to include("total_count" => 2, "total_pages" => 2)
  end

  it "leaves out posts the caller joined or submitted in another workspace" do
    other = create(:workspace)
    create(:workspace_membership, user: me, workspace: other)
    submit(by: me, platform: "linkedin", participants: [me], target: other)

    expect(listed(filter: "mine")).to contain_exactly(mine.id, mine_on_twitter.id)
    expect(listed(filter: "joined")).to eq([joined.id])
  end

  it "narrows filter by platform" do
    expect(listed(filter: "mine", platform: "twitter")).to eq([mine_on_twitter.id])
    expect(listed(filter: "joined", platform: "twitter")).to be_empty
  end

  it "keeps user_id as a filter on the submitter, alone or with filter" do
    expect(listed(user_id: teammate.id)).to contain_exactly(joined.id, untouched.id)
    expect(listed(filter: "joined", user_id: teammate.id)).to eq([joined.id])
    expect(listed(filter: "mine", user_id: teammate.id)).to be_empty
  end
end
