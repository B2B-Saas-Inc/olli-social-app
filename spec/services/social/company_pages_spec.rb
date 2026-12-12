# frozen_string_literal: true

require "rails_helper"

RSpec.describe Social::CompanyPages do
  let(:workspace) { create(:workspace) }

  def page(platform)
    create(:social_account, workspace: workspace, platform_name: platform, account_type: "organization")
  end

  it "syncs LinkedIn right away when the LinkedIn page changes" do
    expect { described_class.new(workspace).choose!("linkedin", page("linkedin")) }
      .to have_enqueued_job(LinkedinSyncJob).with(workspace.id)
  end

  it "syncs LinkedIn when the workspace stops using a LinkedIn page" do
    expect { described_class.new(workspace).choose!("linkedin", nil) }
      .to have_enqueued_job(LinkedinSyncJob).with(workspace.id)
  end

  it "leaves LinkedIn alone when another network's page changes" do
    expect { described_class.new(workspace).choose!("facebook", page("facebook")) }
      .not_to have_enqueued_job(LinkedinSyncJob)
  end
end
