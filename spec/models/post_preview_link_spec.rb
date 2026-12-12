# frozen_string_literal: true

require "rails_helper"

RSpec.describe PostPreviewLink do
  let(:workspace) { create(:workspace) }
  let(:event) { create(:calendar_event, workspace: workspace, user: workspace.owner) }

  it "makes an unguessable token of at least 32 characters" do
    link = described_class.create!(calendar_event: event, workspace: workspace)

    expect(link.token.length).to be >= 32
    expect(link.token).to match(/\A[\w-]+\z/)
    expect(described_class.create!(calendar_event: create(:calendar_event, workspace: workspace), workspace: workspace).token)
      .not_to eq(link.token)
  end

  it "keeps at most one open link per post, and hands the same one back" do
    first = described_class.active_for(event)

    expect(described_class.active_for(event)).to eq(first)
    expect { described_class.create!(calendar_event: event, workspace: workspace) }.to raise_error(ActiveRecord::RecordNotUnique)
  end

  it "makes a new link once the old one is revoked" do
    first = described_class.active_for(event)
    first.revoke!

    second = described_class.active_for(event)

    expect(second).not_to eq(first)
    expect(described_class.open(first.token)).to be_nil
    expect(described_class.open(second.token)).to eq(second)
  end

  it "is deleted with its post" do
    described_class.active_for(event)

    expect { event.destroy! }.to change(described_class, :count).by(-1)
  end

  it "builds its address from APP_URL, then FRONTEND_URL" do
    link = described_class.active_for(event)

    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with("APP_URL").and_return("https://app.example.com/")
    expect(link.url).to eq("https://app.example.com/p/#{link.token}")

    allow(ENV).to receive(:[]).with("APP_URL").and_return(nil)
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with("FRONTEND_URL", anything).and_return("https://front.example.com")
    expect(link.url).to eq("https://front.example.com/p/#{link.token}")
  end

  it "notes a view at most once a minute" do
    link = described_class.active_for(event)

    link.record_view!
    first = link.reload.last_viewed_at
    link.record_view!
    expect(link.reload.last_viewed_at).to eq(first)

    link.update_column(:last_viewed_at, 2.minutes.ago)
    link.record_view!
    expect(link.reload.last_viewed_at).to be > 1.minute.ago
  end

  it "ignores a token that is empty or far too long" do
    expect(described_class.open("")).to be_nil
    expect(described_class.open("a" * 500)).to be_nil
  end
end
