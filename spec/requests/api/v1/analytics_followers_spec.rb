# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Follower figures in workspace analytics" do
  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:member) { member_of(workspace) }
  let(:teammate) { member_of(workspace) }

  def connect(user: member, **attributes)
    create(:integration, workspace: workspace, user: user, last_sync_at: Time.current, **attributes)
  end

  # A count read from LinkedIn's API for one connection.
  def api_reading(integration, count, days_ago:)
    FollowerSnapshot.create!(workspace: workspace, integration: integration, platform: "linkedin",
                             snapshot_date: days_ago.days.ago.to_date, follower_count: count)
  end

  # A reading pushed by one member's Chrome extension.
  def extension_reading(data, days_ago:, user: member)
    token = user.extension_tokens.where(workspace: workspace).first ||
            user.extension_tokens.create!(workspace: workspace)
    token.extension_analytics_snapshots.create!(user: user, workspace: workspace, snapshot_type: "follower_growth",
                                                data: data, collected_at: days_ago.days.ago)
  end

  def followers
    get "/v1/workspaces/#{workspace.slug}/analytics/posts", headers: auth_headers_for(member)
    expect(response).to have_http_status(:ok)

    response.parsed_body["data"].values_at("follower_count", "follower_delta")
  end

  describe "when nothing has reported a count" do
    it "answers unknown rather than zero" do
      expect(followers).to eq([nil, nil])
    end

    it "answers unknown in the workspace summary too" do
      get "/v1/workspaces/#{workspace.slug}/analytics", headers: auth_headers_for(member)

      linkedin = response.parsed_body.dig("data", "linkedin")
      expect(linkedin).to include("follower_count" => nil)
    end

    it "answers unknown for a connection with no reading yet" do
      connect

      expect(followers).to eq([nil, nil])
    end

    it "does not take a connection count for a follower count" do
      extension_reading({ connection_count: 512 }, days_ago: 0)

      expect(followers).to eq([nil, nil])
    end

    [nil, "", "n/a", -1, 12.5].each do |value|
      it "ignores an extension reading whose count is #{value.inspect}" do
        extension_reading({ count: value }, days_ago: 0)

        expect(followers).to eq([nil, nil])
      end
    end

    it "keeps the last usable extension reading when a newer one has no count" do
      extension_reading({ count: 900 }, days_ago: 2)
      extension_reading({ count: nil }, days_ago: 0)

      expect(followers).to eq([900, nil])
    end
  end

  describe "counts from LinkedIn's API" do
    let!(:integration) { connect }

    it "reports the latest count and its change over 30 days" do
      api_reading(integration, 100, days_ago: 45)
      api_reading(integration, 130, days_ago: 0)

      expect(followers).to eq([130, 30])
    end

    it "reports a zero that LinkedIn sent" do
      api_reading(integration, 0, days_ago: 0)

      expect(followers).to eq([0, nil])
    end

    it "reports no change when there is no reading from 30 days ago" do
      api_reading(integration, 100, days_ago: 10)
      api_reading(integration, 130, days_ago: 0)

      expect(followers).to eq([130, nil])
    end

    it "does not compare a stale reading with itself" do
      api_reading(integration, 100, days_ago: 45)

      expect(followers).to eq([100, nil])
    end

    it "does not take the change from another connection's history" do
      other = connect(user: teammate, connected_at: 1.day.ago)
      integration.update!(connected_at: 1.year.ago)
      api_reading(other, 9000, days_ago: 45)
      api_reading(integration, 130, days_ago: 0)

      expect(followers).to eq([130, nil])
    end

    it "reports the primary connection, whichever connection was read last" do
      integration.update!(connected_at: 1.year.ago)
      other = connect(user: teammate, connected_at: 1.day.ago)
      api_reading(integration, 100, days_ago: 45)
      api_reading(integration, 130, days_ago: 1)
      api_reading(other, 9000, days_ago: 0)

      expect(followers).to eq([130, 30])
    end

    it "answers unknown rather than borrowing another connection's count" do
      integration.update!(connected_at: 1.year.ago)
      other = connect(user: teammate, connected_at: 1.day.ago)
      api_reading(other, 9000, days_ago: 0)

      expect(followers).to eq([nil, nil])
    end

    it "answers unknown once the connection is removed" do
      api_reading(integration, 130, days_ago: 0)
      integration.disconnect!

      expect(followers).to eq([nil, nil])
    end
  end

  describe "counts from the Chrome extension" do
    it "reports the latest count and its change over 30 days" do
      extension_reading({ count: 100 }, days_ago: 45)
      extension_reading({ count: 130 }, days_ago: 0)

      expect(followers).to eq([130, 30])
    end

    it "is preferred over LinkedIn's API, without mixing the two" do
      api_reading(connect, 9000, days_ago: 45)
      extension_reading({ count: 130 }, days_ago: 0)

      expect(followers).to eq([130, nil])
    end

    it "reports a zero that the extension read" do
      api_reading(connect, 9000, days_ago: 0)
      extension_reading({ count: 0 }, days_ago: 0)

      expect(followers).to eq([0, nil])
    end

    it "does not compare a stale reading with itself" do
      extension_reading({ count: 100 }, days_ago: 45)

      expect(followers).to eq([100, nil])
    end

    it "does not take the change from another member's readings" do
      extension_reading({ count: 9000 }, days_ago: 45, user: teammate)
      extension_reading({ count: 130 }, days_ago: 0)

      expect(followers).to eq([130, nil])
    end
  end
end
