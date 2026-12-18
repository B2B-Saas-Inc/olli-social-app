# frozen_string_literal: true

require "rails_helper"

# Importing team members from Slack or Google Workspace. Each person gets the
# usual invitation; on the Team plan, seats beyond those the plan includes are
# priced by Stripe before the admin confirms, and bought before anyone is
# invited. Stripe and both directories are stubbed.
RSpec.describe "Member import", type: :request do
  include ActiveJob::TestHelper
  include ActiveSupport::Testing::TimeHelpers

  let(:owner) { create(:user, email: "owner@acme.test") }
  let(:workspace) { create(:workspace, owner: owner) }
  let(:headers) { auth_headers_for(owner) }
  let(:base) { "/v1/workspaces/#{workspace.slug}/member_import" }
  let(:cache) { ActiveSupport::Cache::MemoryStore.new }

  before do
    # Rack::Attack keeps the first store it is given: read it before Rails.cache
    # is stubbed, or later spec files are throttled by this one's requests.
    Rack::Attack.cache.store
    allow(Rails).to receive(:cache).and_return(cache)
    stub_const("ENV", ENV.to_h.merge("FRONTEND_URL" => "https://app.test",
                                     "GOOGLE_CLIENT_ID" => "gid", "GOOGLE_CLIENT_SECRET" => "gsecret",
                                     "GOOGLE_DIRECTORY_REDIRECT_URI" =>
                                       "https://api.test/v1/integrations/google_directory/callback"))
    ActionMailer::Base.deliveries.clear
  end

  def json = response.parsed_body

  def stripe = "https://api.stripe.com/v1"

  describe "listing Slack members" do
    let(:slack_members) do
      [
        { id: "U1", profile: { "email" => "Ada@acme.test", "real_name" => "Ada Lovelace", "image_72" => "https://img/ada" } },
        { id: "U2", profile: { email: "grace@acme.test", real_name: "Grace Hopper" } },
        { id: "U3", deleted: true, profile: { email: "gone@acme.test" } },
        { id: "U4", is_bot: true, profile: { real_name: "Deploy bot" } },
        { id: "USLACKBOT", profile: { real_name: "Slackbot" } },
        { id: "U5", is_restricted: true, profile: { email: "guest@other.test" } },
        { id: "U6", is_ultra_restricted: true, profile: { email: "guest2@other.test" } },
        { id: "U7", profile: { email: "owner@acme.test", real_name: "The owner" } },
        { id: "U8", profile: { email: "invited@acme.test", real_name: "Invited" } }
      ]
    end

    before do
      create(:integration, workspace: workspace, user: owner, platform: "slack", access_token: "xoxb-bot",
                           platform_settings: { "team_id" => "T1" })
      workspace.workspace_invitations.create!(email: "invited@acme.test", inviter: owner)
      stub_request(:get, "https://slack.com/api/users.list").with(query: hash_including({}))
                                                            .to_return do |request|
        cursor = Rack::Utils.parse_query(URI(request.uri).query)["cursor"]
        page = cursor ? slack_members.drop(5) : slack_members.take(5)
        { body: { ok: true, members: page, response_metadata: { next_cursor: cursor ? "" : "next" } }.to_json }
      end
    end

    it "lists the people who can join, and counts those left out by reason" do
      get "#{base}/slack", headers: headers

      expect(response).to have_http_status(:ok)
      expect(json.dig("data", "people")).to eq([
                                                 { "email" => "ada@acme.test", "name" => "Ada Lovelace",
                                                   "photo_url" => "https://img/ada" },
                                                 { "email" => "grace@acme.test", "name" => "Grace Hopper",
                                                   "photo_url" => nil }
                                               ])
      expect(json.dig("data", "skipped")).to eq("deactivated" => 1, "bot" => 2, "guest" => 2,
                                                "member" => 1, "invited" => 1)
      expect(a_request(:get, "https://slack.com/api/users.list").with(query: hash_including("cursor" => "next")))
        .to have_been_made.once
    end

    it "asks for Slack to be connected first" do
      workspace.integrations.update_all(status: Integration.statuses[:inactive])

      get "#{base}/slack", headers: headers

      expect(response).to have_http_status(:unprocessable_content)
      expect(json.dig("error", "code")).to eq("SLACK_NOT_CONNECTED")
    end

    it "is for workspace admins only" do
      get "#{base}/slack", headers: auth_headers_for(member_of(workspace))

      expect(response).to have_http_status(:forbidden)
    end
  end

  describe "reading a Google Workspace directory" do
    let(:token_url) { "https://oauth2.googleapis.com/token" }
    let(:users_url) { "https://admin.googleapis.com/admin/directory/v1/users" }
    let(:revoke_url) { "https://oauth2.googleapis.com/revoke" }
    let(:granted_scope) { MemberImport::GoogleDirectory::SCOPE }
    let(:google_users) do
      [
        { primaryEmail: "lin@acme.test", name: { fullName: "Lin Wei" }, thumbnailPhotoUrl: "https://img/lin" },
        { primaryEmail: "sam@acme.test", name: { fullName: "Sam Ortiz" }, suspended: true },
        { primaryEmail: "old@acme.test", name: { fullName: "Old Account" }, archived: true },
        { primaryEmail: "owner@acme.test", name: { fullName: "The owner" } }
      ]
    end

    before do
      stub_request(:post, token_url).to_return { { body: { access_token: "ya29.t", scope: granted_scope }.to_json } }
      stub_request(:post, revoke_url).to_return(body: "")
    end

    def start_sign_in
      get "#{base}/google/authorize", headers: headers
      URI(json.dig("data", "authorize_url"))
    end

    def finish_sign_in(**params)
      state = Rack::Utils.parse_query(start_sign_in.query).fetch("state")
      get "/v1/integrations/google_directory/callback", params: { code: "c", state: state }.merge(params)
      Rack::Utils.parse_query(URI(response.location).query)
    end

    it "asks Google for read-only directory access, without a refresh token" do
      query = Rack::Utils.parse_query(start_sign_in.query)

      expect(query).to include("scope" => granted_scope, "access_type" => "online", "client_id" => "gid",
                               "redirect_uri" => "https://api.test/v1/integrations/google_directory/callback")
    end

    it "reads the directory, revokes the token, and hands the list to the admin's browser" do
      stub_request(:get, users_url).with(query: hash_including("viewType" => "admin_view"))
                                   .to_return(body: { users: google_users }.to_json)

      query = finish_sign_in

      expect(response).to redirect_to(%r{\Ahttps://app\.test/app/#{workspace.slug}/settings\?})
      expect(query).to include("tab" => "team", "import" => "google")
      expect(a_request(:post, revoke_url).with(body: { "token" => "ya29.t" })).to have_been_made

      get "#{base}/google/#{query.fetch("import_id")}", headers: headers

      expect(json.dig("data", "people")).to eq([{ "email" => "lin@acme.test", "name" => "Lin Wei",
                                                  "photo_url" => "https://img/lin" }])
      expect(json.dig("data", "skipped")).to eq("suspended" => 1, "archived" => 1, "member" => 1)
    end

    it "reads the public directory when the account is not a Google Workspace admin" do
      stub_request(:get, users_url).with(query: hash_including("viewType" => "admin_view")).to_return(status: 403)
      stub_request(:get, users_url).with(query: hash_including("viewType" => "domain_public"))
                                   .to_return(body: { users: google_users.take(1) }.to_json)

      query = finish_sign_in
      get "#{base}/google/#{query.fetch("import_id")}", headers: headers

      expect(json.dig("data", "people").pluck("email")).to eq(["lin@acme.test"])
    end

    it "sends the admin back with the reason when directory access was not granted" do
      stub_request(:post, token_url).to_return(body: { access_token: "ya29.t", scope: "openid" }.to_json)

      query = finish_sign_in

      expect(query).not_to have_key("import_id")
      expect(query.fetch("import_error")).to include("didn't allow reading the directory")
    end

    it "gives the list to no one but the admin who read it" do
      stub_request(:get, users_url).with(query: hash_including({})).to_return(body: { users: google_users }.to_json)
      import_id = finish_sign_in.fetch("import_id")

      get "#{base}/google/#{import_id}", headers: auth_headers_for(member_of(workspace, role: :admin))

      expect(response).to have_http_status(:not_found)
    end

    it "says so when Google sign-in is not set up on the server" do
      stub_const("ENV", ENV.to_h.except("GOOGLE_DIRECTORY_REDIRECT_URI"))

      get "#{base}/google/authorize", headers: headers

      expect(json.dig("error", "code")).to eq("PLATFORM_NOT_CONFIGURED")
    end
  end

  describe "pricing and importing" do
    let(:people) { %w[a@acme.test b@acme.test c@acme.test] }
    let(:billed_quantity) { 2 }
    let(:payment) { :succeeds }
    let(:previews) { [] }
    let(:updates) { [] }

    def stub_stripe
      stub_request(:get, "#{stripe}/subscriptions/sub_team").to_return do
        { body: { id: "sub_team", object: "subscription", customer: "cus_team", status: "active",
                  items: { object: "list", data: [{ id: "si_team", object: "subscription_item",
                                                    quantity: billed_quantity,
                                                    price: { id: "price_team", object: "price",
                                                             recurring: { interval: "month" } } }] } }.to_json }
      end
      stub_request(:get, %r{\A#{stripe}/prices/price_team}).to_return(
        body: { id: "price_team", object: "price", billing_scheme: "tiered", tiers_mode: "graduated",
                tiers: team_tiers }.to_json
      )
      stub_request(:post, "#{stripe}/invoices/create_preview").to_return do |request|
        fields = Rack::Utils.parse_nested_query(request.body)
        previews << fields
        { body: preview_for(fields.dig("subscription_details", "proration_behavior")).to_json }
      end
      stub_request(:post, "#{stripe}/subscriptions/sub_team").to_return do |request|
        updates << Rack::Utils.parse_nested_query(request.body)
        pending = payment == :fails ? { expires_at: 1.day.from_now.to_i } : nil
        { body: { id: "sub_team", object: "subscription", status: "active", latest_invoice: "in_seats",
                  pending_update: pending, items: { object: "list", data: [] } }.to_json }
      end
      stub_request(:post, "#{stripe}/invoices/in_seats/void").to_return(body: { id: "in_seats", object: "invoice",
                                                                                status: "void" }.to_json)
    end

    # Stripe's Team price: 3 seats for a flat amount, then a price per seat.
    def team_tiers
      [{ up_to: 3, flat_amount: 9900, unit_amount: 0 }, { up_to: nil, flat_amount: nil, unit_amount: 2900 }]
    end

    # Today: credit for the unused part of $99 and the rest of the period at
    # $157 for 5 seats. Next month: $157.
    def preview_for(proration_behavior)
      if proration_behavior == "always_invoice"
        { object: "invoice", currency: "usd", amount_due: 2900, total: 2900,
          lines: { object: "list", data: [
            { object: "line_item", amount: -4950, proration: true },
            { object: "line_item", amount: 7850, proration: true }
          ] } }
      else
        { object: "invoice", currency: "usd", amount_due: 15_700, total: 15_700,
          next_payment_attempt: 20.days.from_now.to_i, period_end: 20.days.from_now.to_i,
          lines: { object: "list", data: [{ object: "line_item", amount: 15_700, proration: false }] } }
      end
    end

    def on_team_plan(**attributes)
      put_on_plan(workspace, "team", stripe_subscription_id: "sub_team", stripe_customer_id: "cus_team",
                                     user_count: billed_quantity, **attributes)
    end

    def preview(emails = people)
      post "#{base}/preview", params: { emails: emails }, headers: headers, as: :json
      json.fetch("data")
    end

    def import(emails = people, **quote)
      perform_enqueued_jobs(only: ActionMailer::MailDeliveryJob) do
        post base, params: { emails: emails, source: "slack", **quote }, headers: headers, as: :json
      end
    end

    before do
      member_of(workspace)
      stub_stripe
    end

    context "when the Team plan needs more seats" do
      before { on_team_plan }

      it "prices the seats beyond the three the plan includes with Stripe's figures" do
        data = freeze_time { preview }

        expect(data["seats"]).to include("held" => 2, "adding" => 3, "needed" => 5, "cap" => 3, "included" => 3,
                                         "enough" => false)
        expect(data["billing"]).to include(
          "quantity" => 5, "current_quantity" => 2, "extra_seats" => 2, "added_seats" => 3,
          "seat_price_cents" => 2900, "currency" => "usd", "interval" => "month",
          "credit_cents" => 4950, "charge_cents" => 7850, "due_today_cents" => 2900, "new_total_cents" => 15_700
        )
        expect(previews.map { |fields| fields["subscription_details"].except("proration_date") })
          .to contain_exactly(
            { "items" => { "0" => { "id" => "si_team", "quantity" => "5" } }, "proration_behavior" => "always_invoice" },
            { "items" => { "0" => { "id" => "si_team", "quantity" => "5" } }, "proration_behavior" => "none" }
          )
        expect(previews.first.dig("subscription_details", "proration_date")).to eq(data.dig("billing",
                                                                                            "proration_date").to_s)
        expect(updates).to be_empty
      end

      def confirm_preview(emails = people)
        quote = preview(emails).fetch("billing")
        import(emails, quantity: quote["quantity"], proration_date: quote["proration_date"])
        quote
      end

      it "buys the seats with the previewed proration date, charging the difference now" do
        quote = confirm_preview

        expect(response).to have_http_status(:created)
        expect(updates.sole).to include("items" => { "0" => { "id" => "si_team", "quantity" => "5" } },
                                        "proration_behavior" => "always_invoice",
                                        "payment_behavior" => "pending_if_incomplete",
                                        "proration_date" => quote["proration_date"].to_s)
        expect(workspace.workspace_subscription.reload.user_count).to eq(5)
        expect(workspace.billing_events.pluck(:event_type)).to include("seats.purchased")
      end

      it "then invites everyone with the usual email" do
        confirm_preview

        expect(workspace.workspace_invitations.pending.pluck(:email)).to match_array(people)
        expect(ActionMailer::Base.deliveries.map(&:to)).to match_array(people.map { |email| [email] })
      end

      context "when the card is declined" do
        let(:payment) { :fails }

        it "adds no seats and invites no one" do
          confirm_preview

          expect(response).to have_http_status(:payment_required)
          expect(json["error"]).to include("code" => "PAYMENT_FAILED", "message" => a_string_including("not charged"))
          expect(workspace.workspace_invitations).to be_empty
          expect(workspace.workspace_subscription.reload.user_count).to eq(2)
          expect(ActionMailer::Base.deliveries).to be_empty
        end

        it "voids the unpaid invoice, so the seats cannot be bought later by paying it" do
          confirm_preview

          expect(a_request(:post, "#{stripe}/invoices/in_seats/void")).to have_been_made
        end
      end

      it "charges nothing when the seats needed changed since the preview" do
        quote = preview.fetch("billing")
        import(people.take(2), quantity: quote["quantity"], proration_date: quote["proration_date"])

        expect(response).to have_http_status(:conflict)
        expect(json.dig("error", "code")).to eq("QUOTE_CHANGED")
        expect(updates).to be_empty
        expect(workspace.workspace_invitations).to be_empty
      end

      it "charges nothing on a stale preview" do
        quote = preview.fetch("billing")

        travel(31.minutes) { import(quantity: quote["quantity"], proration_date: quote["proration_date"]) }

        expect(response).to have_http_status(:conflict)
        expect(updates).to be_empty
      end

      it "charges nothing without a preview" do
        import

        expect(response).to have_http_status(:conflict)
        expect(updates).to be_empty
      end

      it "skips people already in the workspace or invited, and charges only for the rest" do
        workspace.workspace_invitations.create!(email: "a@acme.test", inviter: owner)

        data = preview(people + ["owner@acme.test", "not-an-email"])

        expect(data.dig("people", "invitable")).to eq(%w[b@acme.test c@acme.test])
        expect(data.dig("people", "skipped")).to contain_exactly(
          { "email" => "a@acme.test", "reason" => "Already invited" },
          { "email" => "owner@acme.test", "reason" => "Already a member" },
          { "email" => "not-an-email", "reason" => "Not a valid email address" }
        )
        expect(data.dig("billing", "quantity")).to eq(5)
      end
    end

    context "when Stripe already bills enough seats" do
      let(:billed_quantity) { 6 }

      it "needs no charge and invites at once" do
        on_team_plan(user_count: 2)

        expect(preview["billing"]).to be_nil
        import

        expect(response).to have_http_status(:created)
        expect(updates).to be_empty
        expect(workspace.workspace_subscription.reload.user_count).to eq(6)
      end
    end

    it "invites without billing while the plan's included seats are free" do
      on_team_plan

      expect(preview(people.take(1))).to include("billing" => nil)
      import(people.take(1))

      expect(response).to have_http_status(:created)
      expect(a_request(:any, /api\.stripe\.com/)).not_to have_been_made
      expect(workspace.workspace_invitations.pluck(:email)).to eq(["a@acme.test"])
    end

    it "has no seat to sell on the Free plan" do
      put_on_plan(workspace, "free")

      data = preview

      expect(data["billing"]).to be_nil
      expect(data.dig("seats", "refusal")).to include("Upgrade to the Team plan")

      import
      expect(response).to have_http_status(:unprocessable_content)
      expect(json.dig("error", "code")).to eq("NO_SEATS")
    end

    it "sells no seats while the last payment is past due" do
      on_team_plan(status: :past_due)

      expect(preview.dig("seats", "refusal")).to include("last payment for this workspace failed")
      expect(previews).to be_empty
    end

    it "invites any number on a plan with unlimited seats" do
      put_on_plan(workspace, "custom")

      import

      expect(response).to have_http_status(:created)
      expect(json.dig("data", "invited")).to match_array(people)
    end

    it "is for workspace admins only" do
      on_team_plan
      post base, params: { emails: people }, headers: auth_headers_for(member_of(workspace)), as: :json

      expect(response).to have_http_status(:forbidden)
    end
  end
end
