# frozen_string_literal: true

require "rails_helper"

# The post serializer lists participants by user id, which is what the web page's Leave
# button sends. The show response's `included` block and the join response give the
# participation's own id. Either one names a participation on the post.
RSpec.describe "Leaving an amplification", type: :request do
  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:me) { member_of(workspace) }
  let(:teammate) { member_of(workspace) }
  let(:submitter) { member_of(workspace) }
  let(:amplification) { submit }

  let!(:their_participation) { amplification.amplification_participants.create!(user: teammate) }

  before { amplification.amplification_participants.create!(user: me) }

  def member_of(target, *traits)
    create(:user).tap { |user| create(:workspace_membership, *traits, user: user, workspace: target) }
  end

  def submit(target: workspace)
    AmplificationPost.create!(workspace: target, submitted_by: submitter, platform: "linkedin",
                              original_post_id: SecureRandom.uuid)
  end

  def post_path(post_record = amplification, target: workspace)
    "/v1/workspaces/#{target.slug}/amplification_posts/#{post_record.id}"
  end

  def leave(participant_id, as: me, post_record: amplification, target: workspace)
    delete "#{post_path(post_record, target: target)}/participants/#{participant_id}", headers: auth_headers_for(as)
  end

  def remaining
    amplification.amplification_participants.pluck(:user_id)
  end

  it "removes me with the id the post list gives" do
    get "/v1/workspaces/#{workspace.slug}/amplification_posts", headers: auth_headers_for(me)
    participants = response.parsed_body["data"].first.dig("attributes", "participants")
    listed = participants.find { |participant| participant["id"] == me.id }

    leave(listed.fetch("id"))

    expect(response).to have_http_status(:ok)
    expect(remaining).to contain_exactly(teammate.id)
  end

  it "removes me with the id in the show response's included participants" do
    get post_path, headers: auth_headers_for(me)
    included = response.parsed_body.dig("included", "participants")
    listed = included.find { |participant| participant["user_id"] == me.id }

    leave(listed.fetch("id"))

    expect(response).to have_http_status(:ok)
    expect(remaining).to contain_exactly(teammate.id)
  end

  it "removes me with the id the join response gives" do
    newcomer = member_of(workspace)
    post "#{post_path}/participants", headers: auth_headers_for(newcomer)
    participation_id = response.parsed_body.dig("data", "id")

    leave(participation_id, as: newcomer)

    expect(response).to have_http_status(:ok)
    expect(remaining).to contain_exactly(me.id, teammate.id)
  end

  it "leaves my participation on other posts alone" do
    other_post = submit
    other_post.amplification_participants.create!(user: me)

    leave(me.id)

    expect(response).to have_http_status(:ok)
    expect(other_post.amplification_participants.pluck(:user_id)).to contain_exactly(me.id)
  end

  %w[user participation].each do |kind|
    context "with a #{kind} id" do
      let(:their_id) { kind == "user" ? teammate.id : their_participation.id }

      it "lets a workspace admin remove someone else" do
        leave(their_id, as: member_of(workspace, :admin))

        expect(response).to have_http_status(:ok)
        expect(remaining).to contain_exactly(me.id)
      end

      it "stops another member from removing someone else" do
        leave(their_id)

        expect(response).to have_http_status(:forbidden)
        expect(remaining).to contain_exactly(me.id, teammate.id)
      end
    end
  end

  it "answers 404 for a member who has not joined this post" do
    bystander = member_of(workspace)
    submit.amplification_participants.create!(user: bystander)

    leave(bystander.id, as: bystander)

    expect(response).to have_http_status(:not_found)
    expect(AmplificationParticipant.where(user: bystander).count).to eq(1)
  end

  it "answers 404 for a participation that belongs to another post" do
    elsewhere = submit.amplification_participants.create!(user: me)

    leave(elsewhere.id)

    expect(response).to have_http_status(:not_found)
    expect(AmplificationParticipant.exists?(elsewhere.id)).to be(true)
  end

  it "answers 404 for something that is not an id" do
    leave("me")

    expect(response).to have_http_status(:not_found)
    expect(remaining).to contain_exactly(me.id, teammate.id)
  end

  it "does not reach a post in another workspace" do
    other_workspace = create(:workspace)
    foreign = submit(target: other_workspace)
    foreign.amplification_participants.create!(user: me)

    leave(me.id, post_record: foreign)

    expect(response).to have_http_status(:not_found)
    expect(foreign.amplification_participants.pluck(:user_id)).to contain_exactly(me.id)
  end
end
