# frozen_string_literal: true

require "rails_helper"

# What open apps hear on the activity feed when records change.
RSpec.describe "Activity announcements", type: :request do
  let(:workspace) { create(:workspace) }
  let(:owner) { workspace.owner }
  let(:headers) { auth_headers_for(owner) }
  let(:base_url) { "/v1/workspaces/#{workspace.slug}" }
  let(:stream) { "activity_feed_#{workspace.id}" }

  # The messages sent to the workspace while the block runs.
  def announced
    owner
    ActionCable.server.pubsub.clear
    yield
    ActionCable.server.pubsub.broadcasts(stream).map { |message| JSON.parse(message) }
  end

  def message(type, id = nil)
    { "type" => type, "id" => id }
  end

  describe "drafts" do
    it "sends only the type and id when one is created, changed or deleted" do
      draft = nil
      expect(announced { draft = create(:draft, workspace: workspace, user: owner) })
        .to eq([message("draft_updated", draft.id)])
      expect(announced { draft.update!(content: "Changed") }).to eq([message("draft_updated", draft.id)])
      expect(announced { draft.destroy! }).to eq([message("draft_deleted", draft.id)])
    end

    it "is silent about a save that changed nothing" do
      draft = create(:draft, workspace: workspace, user: owner)

      expect(announced { draft.save! }).to be_empty
    end

    it "is silent about a write that was rolled back, and announces the next one" do
      expect(
        announced do
          ActiveRecord::Base.transaction(requires_new: true) do
            create(:draft, workspace: workspace, user: owner)
            raise ActiveRecord::Rollback
          end
        end
      ).to be_empty
      expect(announced { create(:draft, workspace: workspace, user: owner) }.size).to eq(1)
    end

    it "waits for the surrounding transaction to commit" do
      during = nil
      after = announced do
        ActiveRecord::Base.transaction do
          create_list(:draft, 3, workspace: workspace, user: owner)
          during = ActionCable.server.pubsub.broadcasts(stream).size
        end
      end

      expect(during).to eq(0)
      expect(after).to eq([message("draft_updated")])
    end

    it "does not fail the write when the broadcast fails" do
      allow(ActionCable.server).to receive(:broadcast).and_raise("cable is down")

      expect { create(:draft, workspace: workspace, user: owner) }.to change(Draft, :count).by(1)
    end
  end

  describe "campaigns" do
    let(:campaign) { create(:campaign, workspace: workspace, creator: owner) }

    it "announces one created through the API once" do
      plan = SubscriptionPlan.create!(slug: "team", name: "Team", price_per_user_cents: 2900, active: true,
                                      features: [], limits: {})
      WorkspaceSubscription.create!(workspace: workspace, subscription_plan: plan, status: :active, user_count: 1,
                                    price_per_user_cents: 2900)
      sent = announced do
        post "#{base_url}/campaigns", headers: headers,
                                      params: { campaign: { title: "Launch", assigned_user_ids: [owner.id] } }
      end

      expect(response).to have_http_status(:created)
      expect(sent).to eq([message("campaign_updated", Campaign.sole.id)])
    end

    it "announces an edit of only its teams, products or people" do
      campaign.campaign_assignments.create!(user: owner)

      sent = announced do
        patch "#{base_url}/campaigns/#{campaign.id}", headers: headers, as: :json,
                                                      params: { campaign: { assigned_user_ids: [] } }
      end

      expect(response).to have_http_status(:ok)
      expect(sent).to eq([message("campaign_updated", campaign.id)])
    end

    it "announces an assignment added and removed" do
      campaign
      assignment = nil
      expect(announced { assignment = campaign.campaign_assignments.create!(user: owner) })
        .to eq([message("campaign_updated", campaign.id)])
      expect(announced { assignment.destroy! }).to eq([message("campaign_updated", campaign.id)])
    end

    it "announces a deletion" do
      campaign.campaign_assignments.create!(user: owner)

      expect(announced { campaign.destroy! }).to include(message("campaign_deleted", campaign.id))
    end
  end

  describe "calendar events" do
    let(:series) { create(:recurrence_series, workspace: workspace, occurrences: 4) }
    let!(:events) do
      Array.new(4) do |index|
        create(:calendar_event, workspace: workspace, user: owner, recurrence_series: series,
                                occurrence_index: index, scheduled_for: (index + 1).weeks.from_now)
      end
    end

    it "sends one message for a whole recurring series" do
      sent = announced do
        post "#{base_url}/calendar_events", headers: headers, params: {
          calendar_event: { title: "Daily", scheduled_for: 1.day.from_now.iso8601, platform: "linkedin",
                            recurrence: { frequency: "daily", interval: 1, end_type: "after_occurrences",
                                          occurrences: 30 } }
        }
      end

      expect(response).to have_http_status(:created)
      expect(sent).to eq([message("calendar_event_updated")])
    end

    it "announces a bulk edit, which update_all writes" do
      sent = announced do
        patch "#{base_url}/calendar_events/#{events[1].id}", headers: headers,
                                                             params: { recurrence_scope: "all",
                                                                       calendar_event: { title: "Renamed" } }
      end

      expect(response).to have_http_status(:ok)
      expect(sent).to eq([message("calendar_event_updated")])
    end

    %w[all this_and_future].each do |scope|
      it "announces a deletion of #{scope}, which delete_all writes" do
        sent = announced do
          delete "#{base_url}/calendar_events/#{events[2].id}", headers: headers,
                                                                params: { recurrence_scope: scope }
        end

        expect(response).to have_http_status(:ok)
        expect(sent).to eq([message("calendar_event_deleted")])
      end
    end
  end

  describe "publishing, which update_all records" do
    let(:account) { create(:social_account, workspace: workspace, user: owner) }

    def event_with(status)
      create(:calendar_event, workspace: workspace, user: owner, social_account: account, content: "Hello",
                              status: status)
    end

    it "announces a post claimed for sending" do
      event = event_with(:scheduled)

      expect(announced { Social::Dispatcher.publish_now(event) })
        .to eq([message("calendar_event_updated", event.id)])
    end

    it "announces a failure once" do
      event = event_with(:publishing)

      expect(announced { 2.times { Social::Publisher.new(event).fail!("No.", from: :publishing) } })
        .to eq([message("calendar_event_updated", event.id)])
    end

    it "announces a success" do
      event = event_with(:publishing)
      stub_request(:post, "https://api.linkedin.com/rest/posts")
        .to_return(status: 201, body: "", headers: { "x-restli-id" => "urn:li:share:1" })

      sent = announced { Social::Publisher.new(event).call }

      expect(event.reload).to be_status_published
      expect(sent).to eq([message("calendar_event_updated", event.id)])
    end

    it "announces posts that fail because their account's owner was deleted" do
      author = member_of(workspace)
      account.update!(account_type: "organization")
      create(:calendar_event, workspace: workspace, user: author, social_account: account, content: "Hello")

      expect(announced { account.user.send(:fail_posts_waiting_on_my_accounts) })
        .to eq([message("calendar_event_updated")])
    end
  end

  describe "members" do
    it "announces an accepted invitation" do
      put_on_plan(workspace, "team")
      invitation = workspace.workspace_invitations.create!(email: "new@example.com", role: :member, inviter: owner)
      newcomer = create(:user, email: "new@example.com")

      sent = announced { invitation.accept!(newcomer) }

      expect(sent).to eq([message("member_joined", workspace.workspace_memberships.find_by!(user: newcomer).id)])
    end

    it "announces a change of role and a removal" do
      membership = create(:workspace_membership, workspace: workspace)

      expect(announced { membership.update!(role: :admin) }).to eq([message("member_updated", membership.id)])
      expect(announced { membership.destroy! }).to eq([message("member_removed", membership.id)])
    end
  end
end
