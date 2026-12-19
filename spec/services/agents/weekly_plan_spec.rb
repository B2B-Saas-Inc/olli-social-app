# frozen_string_literal: true

require "rails_helper"

RSpec.describe Agents::WeeklyPlan do
  let(:workspace) { create(:workspace) }
  let(:author) { member_of(workspace) }
  let(:membership) { workspace.workspace_memberships.find_by(user_id: author.id) }

  it "is off with two posts a week until the person changes it" do
    expect(described_class.settings(membership)).to eq("enabled" => false, "posts" => 2, "platforms" => [])
  end

  it "keeps the person's choices and refuses ones it can't use", :aggregate_failures do
    described_class.update!(membership, "enabled" => "true", "posts" => "3", "platforms" => ["twitter"])
    expect(described_class.settings(membership.reload)).to eq("enabled" => true, "posts" => 3, "platforms" => ["twitter"])

    expect { described_class.update!(membership, "posts" => 9) }.to raise_error(ArgumentError, /between 1 and 5/)
    expect { described_class.update!(membership, "platforms" => ["myspace"]) }.to raise_error(ArgumentError, /myspace/)
  end

  it "writes for the chosen networks the person can post to, or else all of them", :aggregate_failures do
    create(:social_account, workspace: workspace, user: author, platform_name: "linkedin")
    create(:social_account, workspace: workspace, user: member_of(workspace), platform_name: "twitter")
    expect(described_class.platforms_for(membership)).to eq(["linkedin"])

    described_class.update!(membership, "platforms" => ["twitter"])
    expect(described_class.platforms_for(membership)).to eq(["linkedin"])
  end

  it "leaves Instagram, which needs an image, to people who choose it", :aggregate_failures do
    create(:social_account, workspace: workspace, user: author, platform_name: "instagram")
    create(:social_account, workspace: workspace, user: author, platform_name: "bluesky")
    expect(described_class.platforms_for(membership)).to eq(["bluesky"])

    described_class.update!(membership, "platforms" => ["instagram"])
    expect(described_class.platforms_for(membership)).to eq(["instagram"])
  end
end
