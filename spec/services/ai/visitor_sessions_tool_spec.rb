# frozen_string_literal: true

require "rails_helper"

# The avatar's get_visitor_sessions tool is defined twice: in the registry the
# chat uses, and in the older AvatarTools dispatcher.
RSpec.shared_examples "the avatar visitor session list" do
  let(:user) { create(:user) }
  let(:workspace) { create(:workspace, owner: user) }
  let!(:session) do
    VisitorSession.create!(workspace: workspace, visitor_id: "visitor-1", company: "Analytical Engines",
                           email: "ada@example.com", referrer_source: "linkedin", page_view_count: 3,
                           first_seen_at: 2.days.ago, last_seen_at: 1.hour.ago).reload
  end

  it "returns the workspace's sessions without email or IP address" do
    expect(result).to eq(
      total: 1,
      sessions: [{ id: session.id, visitor_id: "visitor-1", company: "Analytical Engines",
                   referrer_source: "linkedin", page_view_count: 3, first_seen_at: session.first_seen_at,
                   last_seen_at: session.last_seen_at, created_at: session.created_at }]
    )
  end
end

RSpec.describe Ai::AvatarToolRegistry, "#get_visitor_sessions" do
  it_behaves_like "the avatar visitor session list" do
    let(:result) { described_class.registry_for(user: user, workspace: workspace).find(:get_visitor_sessions).call({}) }
  end

  describe Ai::AvatarTools do
    it_behaves_like "the avatar visitor session list" do
      let(:result) { described_class.new(user: user, workspace: workspace).execute("get_visitor_sessions", {}) }
    end
  end
end
