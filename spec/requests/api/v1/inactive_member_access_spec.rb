# frozen_string_literal: true

require "rails_helper"

module InactiveMemberAccessSpec
  # Every route that names a workspace, as [verb, path].
  def self.workspace_routes
    Rails.application.routes.routes.flat_map do |route|
      path = route.path.spec.to_s.delete_suffix("(.:format)")
      next [] unless path.match?(%r{\A/v1/workspaces/:(workspace_)?id\b})

      route.verb.split("|").map { |verb| [verb, path] }
    end
  end
end

# A membership row that is inactive or pending is not access to the workspace,
# even to the member's own records in it.
RSpec.describe "Access with an inactive or pending membership", type: :request do
  let(:workspace) { create(:workspace) }
  let(:user) { create(:user) }

  def join(role: :member, status: :active, as: user)
    create(:workspace_membership, user: as, workspace: workspace, role: role, status: status)
  end

  def call(method, path, params = nil, as: user)
    url = ["/v1/workspaces/#{workspace.slug}", path].compact.join("/")
    public_send(method, url, params: params, headers: auth_headers_for(as))
  end

  def writing_sample
    WritingSample.create!(workspace: workspace, user: user, title: "Voice", content: "Mine", platform: "linkedin")
  end

  def ticket
    SupportTicket.create!(workspace: workspace, user: user, subject: "Help")
  end

  def asset
    Asset.create!(workspace: workspace, uploader: user, name: "Logo", asset_type: :link, url: "https://example.test/a")
  end

  def notification
    Notification.create!(workspace: workspace, user: user, notification_type: "system_announcement", title: "Hi")
  end

  %i[inactive pending].each do |status|
    context "when the membership is #{status}" do
      let!(:membership) { join(status: status) }

      it "refuses the owner deleting the workspace" do
        owner = workspace.owner
        owner.membership_for(workspace).update!(status: status)

        call(:delete, nil, as: owner)

        expect(response).to have_http_status(:forbidden)
        expect(Workspace.exists?(workspace.id)).to be(true)
      end

      it "refuses listing, adding and deleting writing samples" do
        sample = writing_sample

        call(:get, "writing_samples")
        expect(response).to have_http_status(:forbidden)

        expect { call(:post, "writing_samples", { writing_sample: { title: "New", content: "Text" } }) }
          .not_to change(WritingSample, :count)
        expect(response).to have_http_status(:forbidden)

        call(:delete, "writing_samples/#{sample.id}")
        expect(response).to have_http_status(:forbidden)
        expect(WritingSample.exists?(sample.id)).to be(true)
      end

      it "refuses changing or deleting their own draft" do
        draft = create(:draft, workspace: workspace, user: user)

        call(:patch, "drafts/#{draft.id}", { draft: { content: "Changed" } })
        expect(response).to have_http_status(:forbidden)

        call(:delete, "drafts/#{draft.id}")
        expect(response).to have_http_status(:forbidden)
        expect(draft.reload.content).to eq("Test draft content")
      end

      it "refuses changing or deleting their own calendar event" do
        event = create(:calendar_event, workspace: workspace, user: user)

        call(:patch, "calendar_events/#{event.id}", { calendar_event: { title: "Changed" } })
        expect(response).to have_http_status(:forbidden)

        call(:delete, "calendar_events/#{event.id}")
        expect(response).to have_http_status(:forbidden)
        expect(event.reload.title).to eq("Test Event")
      end

      it "refuses changing or deleting their own asset" do
        own = asset

        call(:patch, "assets/#{own.id}", { asset: { name: "Changed" } })
        expect(response).to have_http_status(:forbidden)

        call(:delete, "assets/#{own.id}")
        expect(response).to have_http_status(:forbidden)
        expect(own.reload.name).to eq("Logo")
      end

      it "refuses reading their own support ticket and its messages" do
        own = ticket

        call(:get, "support_tickets/#{own.id}")
        expect(response).to have_http_status(:forbidden)

        call(:get, "support_tickets/#{own.id}/messages")
        expect(response).to have_http_status(:forbidden)
      end

      it "refuses changing or replying to their own support ticket" do
        own = ticket

        call(:patch, "support_tickets/#{own.id}", { support_ticket: { status: "closed" } })
        expect(response).to have_http_status(:forbidden)

        expect { call(:post, "support_tickets/#{own.id}/messages", { body: "Again" }) }
          .not_to change(SupportTicketMessage, :count)
        expect(response).to have_http_status(:forbidden)
        expect(own.reload).to be_status_open
      end

      it "refuses marking or deleting their own notification" do
        own = notification

        call(:patch, "notifications/#{own.id}")
        expect(response).to have_http_status(:forbidden)

        call(:delete, "notifications/#{own.id}")
        expect(response).to have_http_status(:forbidden)
        expect(own.reload.read_at).to be_nil
      end

      it "refuses deleting an amplification post they submitted" do
        post_record = AmplificationPost.create!(workspace: workspace, submitted_by: user,
                                                original_post_id: "urn:li:share:1", platform: "linkedin")

        call(:delete, "amplification_posts/#{post_record.id}")

        expect(response).to have_http_status(:forbidden)
        expect(AmplificationPost.exists?(post_record.id)).to be(true)
      end

      # Deleting the row would clear the way to accept an invitation again.
      it "keeps their membership row, so an invitation cannot bring them back" do
        invitation = workspace.workspace_invitations.create!(email: user.email, role: "admin", inviter: workspace.owner)

        call(:delete, "memberships/#{membership.id}")
        expect(response).to have_http_status(:forbidden)

        post "/v1/invitations/#{invitation.token}/accept", headers: auth_headers_for(user)
        expect(response).to have_http_status(:unprocessable_content)
        expect(membership.reload).to have_attributes(status: status.to_s, role: "member")
      end

      it "refuses their API key on their own writing samples" do
        plan = SubscriptionPlan.find_or_create_by!(slug: "team") do |p|
          p.assign_attributes(name: "Team", price_per_user_cents: 2900, active: true, features: [], limits: {})
        end
        WorkspaceSubscription.create!(workspace: workspace, subscription_plan: plan, status: :active,
                                      user_count: 1, price_per_user_cents: 2900)
        token = ApiKey.generate_for(user, name: "MCP").fetch(:token)

        get "/v1/workspaces/#{workspace.slug}/writing_samples", headers: { "X-API-Key" => token }

        expect(response).to have_http_status(:forbidden)
      end

      # The check sits before any record lookup, so made-up IDs reach it too.
      it "refuses every route that names a workspace" do
        # Where the OAuth callback route sends a browser it lets through.
        stub_const("ENV", ENV.to_h.merge("FRONTEND_URL" => "https://app.test"))
        headers = auth_headers_for(user)

        allowed = InactiveMemberAccessSpec.workspace_routes.filter_map do |verb, path|
          url = path.sub(%r{(?<=\A/v1/workspaces/):(workspace_)?id}, workspace.slug)
                    .gsub(/:\w+/) { SecureRandom.uuid }
          public_send(verb.downcase, url, headers: headers)
          "#{verb} #{path} -> #{response.status}" unless response.status == 403
        end

        expect(InactiveMemberAccessSpec.workspace_routes.size).to be > 100
        expect(allowed).to eq([])
      end
    end
  end

  describe "an active member" do
    before { join }

    it "still works with their writing samples" do
      call(:post, "writing_samples", { writing_sample: { title: "New", content: "Text" } })
      expect(response).to have_http_status(:created)

      call(:get, "writing_samples")
      expect(response).to have_http_status(:ok)
    end

    it "can still leave the workspace" do
      call(:delete, "memberships/#{user.membership_for(workspace).id}")

      expect(response).to have_http_status(:ok)
      expect(user.membership_for(workspace)).to be_nil
    end
  end

  describe "someone with no membership row" do
    it "is still told the workspace is not found" do
      call(:get, "writing_samples")

      expect(response).to have_http_status(:not_found)
    end
  end

  describe "a superadmin whose membership is inactive" do
    let(:user) { create(:user, :superadmin) }

    it "keeps the access superadmins had" do
      join(status: :inactive)

      call(:delete, nil)

      expect(response).to have_http_status(:ok)
      expect(Workspace.exists?(workspace.id)).to be(false)
    end
  end
end
