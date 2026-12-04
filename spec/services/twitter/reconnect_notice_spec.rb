# frozen_string_literal: true

require "rails_helper"

RSpec.describe Twitter::ReconnectNotice do
  include ActiveJob::TestHelper

  let(:workspace) { create(:workspace, name: "Acme") }
  let(:admin) { workspace.owner }
  let(:member) { member_of(workspace) }
  let(:integration) { twitter_connection(workspace, user: member) }
  let(:elsewhere) { "X allows one Olli Social connection per X account, so reconnecting here can disconnect it elsewhere." }

  def refuse(connection)
    Social::RequireReconnect.call(connection, credentials: [connection.access_token, connection.refresh_token])
  end

  def told
    Notification.where(title: "Reconnect X").map(&:user)
  end

  def copy_for(user)
    Notification.find_by!(user: user, title: "Reconnect X").body
  end

  def same_x_account(**attributes)
    create(:integration, { platform: "twitter", platform_settings: integration.platform_settings }.merge(attributes))
  end

  it "tells only the owner about a personal account, naming the handle" do
    refuse(integration)

    expect(told).to eq([member])
    expect(copy_for(member)).to eq(
      "X stopped accepting your connection for @olli in Acme, so Olli Social can't publish for it. " \
      "Scheduled posts for it will fail until you reconnect. " \
      "Sign in to x.com as @olli, then open Settings > Integrations and add the account again."
    )
  end

  it "also tells the workspace admins about a company account, asking them to ask the owner" do
    refuse(twitter_connection(workspace, user: member, account_type: "organization"))

    expect(told).to contain_exactly(member, admin)
    expect(copy_for(admin)).to eq(
      "#{member.display_name}'s X connection for @olli in Acme stopped working. " \
      "Ask them to reconnect it in Settings > Integrations."
    )
  end

  it "manages without a handle" do
    integration.update!(platform_settings: {})

    refuse(integration)

    expect(copy_for(member)).to include("your connection in Acme", "Sign in to x.com as that account")
  end

  it "warns when the same X account is connected somewhere else" do
    same_x_account

    refuse(integration)

    expect(copy_for(member)).to end_with(elsewhere)
  end

  it "does not warn about a connection that was disconnected" do
    same_x_account(status: :inactive)

    refuse(integration)

    expect(copy_for(member)).not_to include(elsewhere)
  end

  it "links to the integration settings" do
    refuse(integration)

    expect(Notification.find_by!(title: "Reconnect X").data).to include(
      "link" => "/app/#{workspace.slug}/settings?tab=integrations", "platform" => "twitter"
    )
  end

  it "emails the same words, with X in the subject" do
    stub_twitter_env

    mail = ConnectionMailer.reconnect(member, integration)

    expect(mail.subject).to eq("Reconnect X to Olli Social")
    expect(mail.text_part.decoded).to include("your connection for @olli in Acme",
                                              "https://app.test/app/#{workspace.slug}/settings?tab=integrations")
    expect(mail.html_part.decoded).to include("Reconnect X")
  end
end
