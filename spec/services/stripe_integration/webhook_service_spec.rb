# frozen_string_literal: true

require "rails_helper"

RSpec.describe StripeIntegration::WebhookService do
  include ActiveJob::TestHelper

  let(:workspace) { create(:workspace, name: "Acme") }
  let(:deliveries) { ActionMailer::Base.deliveries }
  let(:plan) do
    SubscriptionPlan.create!(name: "Team", slug: "team", price_per_user_cents: 9900, features: [], limits: {})
  end

  before do
    deliveries.clear
    WorkspaceSubscription.create!(
      workspace: workspace, subscription_plan: plan, status: :active, user_count: 1,
      price_per_user_cents: 9900, stripe_customer_id: "cus_test", stripe_subscription_id: "sub_test"
    )
  end

  describe "#process" do
    it "emails the workspace owner when Stripe deletes the subscription" do
      perform_enqueued_jobs(only: ActionMailer::MailDeliveryJob) do
        described_class.new.process(
          event_id: "evt_test",
          event_type: "customer.subscription.deleted",
          data: { "id" => "sub_test", "customer" => "cus_test", "status" => "canceled",
                  "metadata" => { "workspace_id" => workspace.id } }
        )
      end

      expect(deliveries.map(&:to)).to eq([[workspace.owner.email]])
      mail = deliveries.last
      expect(mail.subject).to eq("Your Olli Social subscription was canceled")
      [mail.html_part, mail.text_part].each do |part|
        expect(part.decoded).to include("Acme", "https://app.ollisocial.com/billing")
      end
    end
  end
end
