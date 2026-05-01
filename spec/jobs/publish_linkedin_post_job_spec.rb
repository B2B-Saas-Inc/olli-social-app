# frozen_string_literal: true

require "rails_helper"

RSpec.describe PublishLinkedinPostJob, type: :job do
  let(:workspace)   { create(:workspace) }
  let(:user)        { create(:user) }
  let(:integration) do
    create(:integration,
           workspace: workspace,
           user: user,
           platform: "linkedin",
           status: :active,
           platform_settings: {
             "linkedin_user_id" => "abc123",
             "display_name" => "Test User",
             "selected_organization_id" => "org456",
             "selected_organization_name" => "Test Org"
           })
  end

  let(:calendar_event) do
    create(:calendar_event,
           workspace: workspace,
           user: user,
           integration: integration,
           author_type: "personal",
           content: "Hello LinkedIn!",
           platform: "linkedin",
           scheduled_for: 1.minute.from_now,
           status: :scheduled)
  end

  describe "#perform" do
    context "when posting as personal profile succeeds" do
      before do
        post_service = instance_double(Linkedin::PostService)
        allow(Linkedin::PostService).to receive(:new).with(integration).and_return(post_service)
        allow(post_service).to receive(:create_user_post).and_return({ "id" => "urn:li:ugcPost:999" })
      end

      it "marks the calendar event as published" do
        described_class.new.perform(calendar_event.id)
        expect(calendar_event.reload.status).to eq("published")
      end

      it "saves the linkedin_post_id" do
        described_class.new.perform(calendar_event.id)
        expect(calendar_event.reload.linkedin_post_id).to eq("urn:li:ugcPost:999")
      end
    end

    context "when posting as organization succeeds" do
      let(:calendar_event) do
        create(:calendar_event,
               workspace: workspace, user: user, integration: integration,
               author_type: "organization", content: "Hello from Org!",
               platform: "linkedin", scheduled_for: 1.minute.from_now, status: :scheduled)
      end

      before do
        post_service = instance_double(Linkedin::PostService)
        allow(Linkedin::PostService).to receive(:new).with(integration).and_return(post_service)
        allow(post_service).to receive(:create_organization_post).and_return({ "id" => "urn:li:ugcPost:888" })
      end

      it "marks the calendar event as published" do
        described_class.new.perform(calendar_event.id)
        expect(calendar_event.reload.status).to eq("published")
      end
    end

    context "when the LinkedIn API raises an error" do
      before do
        post_service = instance_double(Linkedin::PostService)
        allow(Linkedin::PostService).to receive(:new).with(integration).and_return(post_service)
        allow(post_service).to receive(:create_user_post).and_raise(Faraday::Error, "API error")
        allow_any_instance_of(NotificationOrchestratorService).to receive(:deliver!)
      end

      it "marks the calendar event as failed" do
        described_class.new.perform(calendar_event.id)
        expect(calendar_event.reload.status).to eq("failed")
      end

      it "creates a failure notification for the user" do
        expect do
          described_class.new.perform(calendar_event.id)
        end.to change(Notification, :count).by(1)

        notification = Notification.last
        expect(notification.user).to eq(user)
        expect(notification.notification_type).to eq("content_failed")
      end
    end
  end
end
