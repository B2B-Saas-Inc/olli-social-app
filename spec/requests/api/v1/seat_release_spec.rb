# frozen_string_literal: true

require "rails_helper"

# When people leave, Stripe stops billing for their seats: the subscription is
# lowered to the seats still held (members and pending invitations), never
# below those the plan includes, with the unused part credited to the next
# invoice. Stripe is stubbed.
RSpec.describe "Releasing seats", type: :request do
  include ActiveJob::TestHelper

  let(:owner) { create(:user) }
  let(:workspace) { create(:workspace, owner: owner) }
  let(:headers) { auth_headers_for(owner) }
  let(:base) { "/v1/workspaces/#{workspace.slug}" }
  let(:billed) { 6 }
  let(:updates) { [] }
  let(:stripe) { "https://api.stripe.com/v1/subscriptions/sub_team" }

  before do
    stub_request(:get, stripe).to_return do
      { body: { id: "sub_team", object: "subscription", status: "active",
                items: { object: "list", data: [{ id: "si_team", object: "subscription_item",
                                                  quantity: billed }] } }.to_json }
    end
    stub_request(:post, stripe).to_return do |request|
      updates << Rack::Utils.parse_nested_query(request.body)
      { body: { id: "sub_team", object: "subscription", status: "active" }.to_json }
    end
  end

  def on_team_plan(**attributes)
    put_on_plan(workspace, "team", stripe_subscription_id: "sub_team", stripe_customer_id: "cus_team",
                                   user_count: billed, **attributes)
  end

  # Owner plus four members and one pending invitation: six seats held.
  def fill_seats
    members = Array.new(4) { member_of(workspace) }
    invitation = workspace.workspace_invitations.create!(email: "new@acme.test", inviter: owner)
    [members, invitation]
  end

  def remove(membership)
    perform_enqueued_jobs(only: ReleaseSeatsJob) do
      delete "#{base}/memberships/#{membership.id}", headers: headers
    end
    expect(response).to have_http_status(:ok)
  end

  def membership_of(user) = workspace.workspace_memberships.find_by!(user: user)

  context "with the Team plan" do
    before { on_team_plan }

    it "lowers the billed seats to those still held when a member is removed, crediting the rest" do
      members, = fill_seats

      remove(membership_of(members.first))

      expect(updates.sole).to include("items" => { "0" => { "id" => "si_team", "quantity" => "5" } },
                                      "proration_behavior" => "create_prorations")
      expect(workspace.workspace_subscription.reload.user_count).to eq(5)
      expect(workspace.billing_events.pluck(:event_type)).to include("seats.released")
    end

    it "releases the seat of a revoked invitation" do
      _, invitation = fill_seats

      perform_enqueued_jobs(only: ReleaseSeatsJob) do
        delete "#{base}/invitations/#{invitation.id}", headers: headers
      end

      expect(updates.sole.dig("items", "0", "quantity")).to eq("5")
    end

    it "releases the seat of a member who is deactivated" do
      members, = fill_seats

      perform_enqueued_jobs(only: ReleaseSeatsJob) do
        patch "#{base}/memberships/#{membership_of(members.first).id}",
              params: { membership: { status: "inactive" } }, headers: headers, as: :json
      end

      expect(updates.sole.dig("items", "0", "quantity")).to eq("5")
    end

    it "never goes below the seats the plan includes" do
      members, invitation = fill_seats
      invitation.destroy!
      members.drop(1).each { |user| membership_of(user).destroy! }
      clear_enqueued_jobs

      remove(membership_of(members.first))

      expect(updates.sole.dig("items", "0", "quantity")).to eq("3")
    end

    it "releases seats held by invitations that have expired" do
      fill_seats
      workspace.workspace_invitations.update_all(expires_at: 1.hour.ago)

      perform_enqueued_jobs { Recurring::ReleaseExpiredInvitationSeatsJob.perform_now }

      expect(updates.sole.dig("items", "0", "quantity")).to eq("5")
    end

    it "leaves Stripe alone when it bills no more than the seats held" do
      members, = fill_seats
      workspace.workspace_subscription.update!(user_count: 5)

      remove(membership_of(members.first))

      expect(updates).to be_empty
    end
  end

  it "changes nothing in Stripe for a workspace whose seats Olli sets" do
    on_team_plan(manual_override: true)
    members, = fill_seats

    remove(membership_of(members.first))

    expect(a_request(:any, /api\.stripe\.com/)).not_to have_been_made
  end

  it "changes nothing while the last payment has failed" do
    on_team_plan(status: :past_due)
    members, = fill_seats

    remove(membership_of(members.first))

    expect(updates).to be_empty
  end
end
