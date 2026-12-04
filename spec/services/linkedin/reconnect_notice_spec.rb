# frozen_string_literal: true

require "rails_helper"

RSpec.describe Linkedin::ReconnectNotice do
  include ActiveJob::TestHelper

  let(:workspace) { create(:workspace) }
  let(:admin) { workspace.owner }
  let(:member) { member_of(workspace) }
  let(:integration) { linkedin_connection(workspace, user: member) }

  def refuse(connection)
    Linkedin::RequireReconnect.call(connection, credentials: [connection.access_token, connection.refresh_token])
  end

  def told
    Notification.where(title: described_class::TITLE).map(&:user)
  end

  def emailed
    enqueued_jobs.select { |job| job[:args].first == "ConnectionMailer" }
                 .map { |job| ActiveJob::Arguments.deserialize(job[:args]).last[:args].first }
  end

  it "tells only the owner about a personal profile" do
    refuse(integration)

    expect(told).to eq([member])
    expect(emailed).to eq([member])
  end

  it "also tells the workspace admins when a company page is included" do
    second_admin = member_of(workspace, role: :admin)

    refuse(with_company_page(integration))

    expect(told).to contain_exactly(member, admin, second_admin)
    expect(emailed).to contain_exactly(member, admin, second_admin)
  end

  it "counts a company page the member can publish to but has not selected" do
    Social::AccountSync.new(integration).upsert([{ external_id: "55", account_type: "organization", name: "Acme" }])

    refuse(integration)

    expect(told).to contain_exactly(member, admin)
  end

  it "tells an owner who is also an admin once" do
    refuse(with_company_page(linkedin_connection(workspace)))

    expect(told).to eq([admin])
    expect(emailed).to eq([admin])
  end

  it "words the admin's copy so they ask the owner" do
    refuse(with_company_page(integration))

    owner_copy = Notification.find_by!(user: member, title: described_class::TITLE).body
    admin_copy = Notification.find_by!(user: admin, title: described_class::TITLE).body
    expect(owner_copy).to start_with("LinkedIn stopped accepting your connection in #{workspace.name}")
    expect(admin_copy).to include("#{member.display_name}'s LinkedIn connection", "Ask them to reconnect it")
  end

  it "links to the integration settings" do
    refuse(integration)

    expect(Notification.find_by!(title: described_class::TITLE).data["link"])
      .to eq("/app/#{workspace.slug}/settings?tab=integrations")
  end

  it "skips an owner who has left the workspace, and suspended admins" do
    suspended = member_of(workspace, role: :admin)
    suspended.update!(disabled_at: Time.current)
    with_company_page(integration)
    member.workspace_memberships.find_by!(workspace: workspace).update!(status: :inactive)

    refuse(integration)

    expect(told).to eq([admin])
  end

  it "emails even when the owner has system emails off" do
    expect(NotificationPreference.for(member, workspace).channel_enabled?("system_announcement", :email)).to be(false)

    expect { refuse(integration) }.to have_enqueued_mail(ConnectionMailer, :linkedin_reconnect)
  end

  it "still emails when the in-app notification fails" do
    allow(NotificationService).to receive(:new).and_raise(ActiveRecord::ConnectionTimeoutError)

    expect { refuse(integration) }.to have_enqueued_mail(ConnectionMailer, :linkedin_reconnect)
  end

  it "gives an older connection an account to show the badge on" do
    expect(integration.social_accounts).to be_empty

    refuse(integration)

    expect(integration.social_accounts.reload.map(&:account_type)).to eq(["personal"])
  end
end
