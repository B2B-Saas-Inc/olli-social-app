# frozen_string_literal: true

require "rails_helper"

# The avatar's campaign, draft and ICP write tools are defined twice, in the
# registry the chat uses and in the older AvatarTools dispatcher. Both must allow
# what the REST endpoints allow, and no more.
RSpec.shared_examples "the avatar write permissions" do
  let(:workspace) { create(:workspace) }
  let(:user) { member_of(workspace) }
  let(:admin) { member_of(workspace, role: :admin) }
  let(:colleague) { member_of(workspace) }

  def subscribe(**attributes)
    plan = SubscriptionPlan.find_or_create_by!(slug: "team") do |p|
      p.name = "Team"
      p.price_per_user_cents = 2900
      p.active = true
    end
    WorkspaceSubscription.create!(workspace: workspace, subscription_plan: plan, status: :active,
                                  user_count: 1, price_per_user_cents: 2900, **attributes)
  end

  def expect_refused(result, message)
    expect(result).to include(success: false, errors: [include(message)])
  end

  describe "create_campaign" do
    def create_campaign(as:)
      run_tool(:create_campaign, as: as, title: "Launch")
    end

    def expect_no_campaign(as:)
      expect { expect_refused(create_campaign(as: as), "workspace admin") }.not_to change(Campaign, :count)
    end

    it "lets an admin create one in a subscribed workspace" do
      subscribe

      expect(create_campaign(as: admin)).to include(success: true)
      expect(workspace.campaigns.sole).to have_attributes(title: "Launch", created_by_id: admin.id)
    end

    it "lets a superadmin who is not an admin here" do
      subscribe
      user.update!(superadmin: true)

      expect(create_campaign(as: user)).to include(success: true)
    end

    it "keeps access while a payment is past due" do
      subscribe(status: :past_due)

      expect(create_campaign(as: admin)).to include(success: true)
    end

    it "refuses a member" do
      subscribe

      expect_no_campaign(as: user)
    end

    it "refuses a workspace with no subscription" do
      expect_no_campaign(as: admin)
    end

    it "refuses a canceled subscription" do
      subscribe(status: :canceled)

      expect_no_campaign(as: admin)
    end
  end

  describe "update_campaign" do
    # Its creator, to show that having made a campaign gives no right to it.
    let(:campaign) { workspace.campaigns.create!(title: "Launch", status: :active, created_by_id: user.id) }

    def rename(as:, **changes)
      run_tool(:update_campaign, as: as, id: campaign.id, title: "Renamed", **changes)
    end

    it "lets an admin change it" do
      expect(rename(as: admin)).to include(success: true)
      expect(campaign.reload.title).to eq("Renamed")
    end

    it "refuses a member" do
      expect_refused(rename(as: user, status: "archived"), "Only a workspace admin can change campaigns")
      expect(campaign.reload).to have_attributes(title: "Launch", status: "active")
    end
  end

  describe "delete_campaign" do
    let(:campaign) { workspace.campaigns.create!(title: "Launch", status: :active, created_by_id: user.id) }

    def archive(as:)
      run_tool(:delete_campaign, as: as, id: campaign.id)
    end

    it "lets an admin archive it" do
      expect(archive(as: admin)).to include(success: true)
      expect(campaign.reload).to be_status_archived
    end

    it "refuses a member" do
      expect_refused(archive(as: user), "Only a workspace admin can archive campaigns")
      expect(campaign.reload).to be_status_active
    end
  end

  describe "update_draft" do
    let(:draft) { create(:draft, workspace: workspace, user: colleague, content: "First version") }

    def rewrite(as:)
      run_tool(:update_draft, as: as, draft_id: draft.id, content: "Second version")
    end

    it "lets its creator change it" do
      expect(rewrite(as: colleague)).to include(success: true)
      expect(draft.reload.content).to eq("Second version")
    end

    it "lets an admin change a colleague's" do
      expect(rewrite(as: admin)).to include(success: true)
      expect(draft.reload.content).to eq("Second version")
    end

    it "refuses another member" do
      expect_refused(rewrite(as: user), "You can only change your own drafts")
      expect(draft.reload.content).to eq("First version")
    end
  end

  describe "delete_draft" do
    let!(:draft) { create(:draft, workspace: workspace, user: colleague) }

    def delete(as:)
      run_tool(:delete_draft, as: as, draft_id: draft.id)
    end

    it "lets its creator delete it" do
      expect { expect(delete(as: colleague)).to include(success: true) }.to change(Draft, :count).by(-1)
    end

    it "lets an admin delete a colleague's" do
      expect { expect(delete(as: admin)).to include(success: true) }.to change(Draft, :count).by(-1)
    end

    it "refuses another member" do
      expect { expect_refused(delete(as: user), "You can only delete your own drafts") }.not_to change(Draft, :count)
    end
  end

  describe "create_icp" do
    it "lets an admin create one, keeping the targeting details as criteria" do
      result = run_tool(:create_icp, as: admin, name: "Founders", description: "Early stage",
                                     job_titles: "CEO", company_size: "1-10", goals: "")

      expect(result).to include(success: true)
      expect(workspace.icps.sole).to have_attributes(
        name: "Founders", description: "Early stage", creator: admin,
        criteria: { "job_titles" => "CEO", "company_size" => "1-10" }
      )
    end

    it "reports a missing name" do
      expect(run_tool(:create_icp, as: admin, name: "")).to include(success: false, errors: ["Name can't be blank"])
    end

    it "refuses a member" do
      expect { expect_refused(run_tool(:create_icp, as: user, name: "Founders"), "Only a workspace admin can create ICPs") }
        .not_to change(ICP, :count)
    end
  end
end

RSpec.describe Ai::AvatarToolRegistry, "#all_tools" do
  it_behaves_like "the avatar write permissions" do
    def run_tool(name, as:, **args)
      described_class.registry_for(user: as, workspace: workspace).find(name).call(args)
    end
  end

  describe Ai::AvatarTools do
    it_behaves_like "the avatar write permissions" do
      def run_tool(name, as:, **args)
        described_class.new(user: as, workspace: workspace).execute(name.to_s, args.stringify_keys)
      end
    end
  end
end
