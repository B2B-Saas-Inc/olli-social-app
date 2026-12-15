# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Assignees and campaign links stay inside their workspace", type: :request do
  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:other_workspace) { create(:workspace) }
  let(:outsider) { create(:user, email: "outsider@elsewhere.example", display_name: "Foreign Person") }
  let(:colleague) { member("colleague@ours.example") }
  let(:campaign) { create(:campaign, workspace: workspace, creator: admin) }

  before do
    create(:workspace_membership, workspace: other_workspace, user: outsider)
    plan = SubscriptionPlan.create!(name: "Team", slug: "team", price_per_user_cents: 1000,
                                    stripe_price_id: "price_team", active: true, features: [], limits: {})
    WorkspaceSubscription.create!(workspace: workspace, subscription_plan: plan, status: :active,
                                  user_count: 1, price_per_user_cents: 1000)
  end

  def admin
    workspace.owner
  end

  def headers
    auth_headers_for(admin)
  end

  def base
    "/v1/workspaces/#{workspace.slug}"
  end

  def unknown_id
    SecureRandom.uuid
  end

  def member(email, status: :active)
    create(:workspace_membership, workspace: workspace, user: create(:user, email: email), status: status).user
  end

  def expect_refused(message)
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include(message)
  end

  def expect_no_trace_of_outsider
    expect(response.body).not_to include(outsider.email)
    expect(response.body).not_to include(outsider.display_name)
    expect(Notification.where(user: outsider)).to be_empty
  end

  describe "a calendar event's assignee" do
    let(:refusal) { "Assigned to is not an active member of this workspace" }
    let(:weekly) { { recurrence: { frequency: "weekly", interval: 1, end_type: "after_occurrences", occurrences: 3 } } }
    let(:event) { create(:calendar_event, workspace: workspace, user: admin, assigned_to: colleague) }

    def create_event(assignee_id, extra = {})
      post "#{base}/calendar_events",
           params: { calendar_event: { title: "Secret post", platform: "linkedin",
                                       scheduled_for: 1.day.from_now.iso8601,
                                       assigned_to_id: assignee_id }.merge(extra) },
           headers: headers, as: :json
    end

    def update_event(target, attributes, extra = {})
      patch "#{base}/calendar_events/#{target.id}", params: { calendar_event: attributes }.merge(extra),
                                                    headers: headers, as: :json
    end

    def create_series(assignee)
      create_event(assignee.id, weekly)
      expect(response).to have_http_status(:created)
      workspace.calendar_events.order(:occurrence_index).to_a
    end

    it "accepts an active member and notifies them" do
      create_event(colleague.id)

      expect(response).to have_http_status(:created)
      expect(workspace.calendar_events.sole.assigned_to).to eq(colleague)
      expect(Notification.where(user: colleague).count).to eq(1)
    end

    it "accepts no assignee, sent as null or as an empty string" do
      [nil, ""].each do |blank|
        create_event(blank)

        expect(response).to have_http_status(:created)
      end
      expect(workspace.calendar_events.pluck(:assigned_to_id)).to eq([nil, nil])
    end

    it "refuses a person from another workspace, without showing or notifying them" do
      expect { create_event(outsider.id) }.not_to change(CalendarEvent, :count)

      expect_refused(refusal)
      expect_no_trace_of_outsider
    end

    it "refuses an id that matches nobody" do
      expect { create_event(unknown_id) }.not_to change(CalendarEvent, :count)

      expect_refused(refusal)
    end

    it "refuses an id that is not a UUID instead of dropping it" do
      expect { create_event("not-a-uuid") }.not_to change(CalendarEvent, :count)

      expect_refused(refusal)
    end

    %i[inactive pending].each do |status|
      it "refuses a member who is #{status}" do
        person = member("#{status}@ours.example", status: status)

        expect { create_event(person.id) }.not_to change(CalendarEvent, :count)

        expect_refused(refusal)
        expect(Notification.where(user: person)).to be_empty
      end
    end

    it "refuses a recurring event for a person from another workspace" do
      expect { create_event(outsider.id, weekly) }.not_to change(CalendarEvent, :count)

      expect_refused(refusal)
      expect(RecurrenceSeries.count).to eq(0)
      expect_no_trace_of_outsider
    end

    it "refuses reassigning to a person from another workspace" do
      update_event(event, { assigned_to_id: outsider.id })

      expect_refused(refusal)
      expect(event.reload.assigned_to).to eq(colleague)
      expect_no_trace_of_outsider
    end

    it "refuses an unreadable id on update instead of clearing the assignee" do
      update_event(event, { assigned_to_id: "not-a-uuid" })

      expect_refused(refusal)
      expect(event.reload.assigned_to).to eq(colleague)
    end

    it "clears the assignee when sent an empty string" do
      update_event(event, { assigned_to_id: "" })

      expect(response).to have_http_status(:ok)
      expect(event.reload.assigned_to_id).to be_nil
    end

    %w[this this_and_future all].each do |scope|
      it "refuses reassigning a series (#{scope}) to a person from another workspace" do
        events = create_series(colleague)

        update_event(events.first, { assigned_to_id: outsider.id }, { recurrence_scope: scope })

        expect_refused(refusal)
        expect(workspace.calendar_events.distinct.pluck(:assigned_to_id)).to eq([colleague.id])
        expect_no_trace_of_outsider
      end
    end

    it "still edits an event whose assignee has since left, when the client sends them again" do
      target = event
      colleague.membership_for(workspace).destroy!

      update_event(target, { title: "Edited", assigned_to_id: colleague.id })

      expect(response).to have_http_status(:ok)
      expect(target.reload).to have_attributes(title: "Edited", assigned_to_id: colleague.id)
    end

    it "does not copy an assignee who has left onto the rest of a series" do
      events = create_series(colleague)
      replacement = member("replacement@ours.example")
      events.last.update!(assigned_to: replacement)
      colleague.membership_for(workspace).destroy!

      update_event(events.first, { title: "Renamed", assigned_to_id: colleague.id }, { recurrence_scope: "all" })

      expect(response).to have_http_status(:ok)
      expect(events.map { |e| e.reload.title }.uniq).to eq(["Renamed"])
      expect(events.map(&:assigned_to_id)).to eq([colleague.id, colleague.id, replacement.id])
    end

    it "still copies a current member onto the rest of a series" do
      events = create_series(colleague)
      events.last.update!(assigned_to: member("replacement@ours.example"))

      update_event(events.first, { assigned_to_id: colleague.id }, { recurrence_scope: "all" })

      expect(response).to have_http_status(:ok)
      expect(events.map { |e| e.reload.assigned_to_id }.uniq).to eq([colleague.id])
    end
  end

  def create_campaign(attributes)
    post "#{base}/campaigns", params: { campaign: { title: "Secret launch" }.merge(attributes) },
                              headers: headers, as: :json
  end

  def update_campaign(campaign, attributes)
    patch "#{base}/campaigns/#{campaign.id}", params: { campaign: attributes }, headers: headers, as: :json
  end

  def related_ids(relationship)
    response.parsed_body.dig("data", "relationships", relationship, "data").pluck("id")
  end

  {
    team_ids: [Team, :teams, :campaign_teams, :team_id],
    product_ids: [Product, :products, :campaign_products, :product_id],
    icp_ids: [ICP, :icps, :campaign_icps, :icp_id],
    industry_ids: [Industry, :industries, :campaign_industries, :industry_id]
  }.each do |param, (model, relationship, links, key)|
    describe "a campaign's #{param}" do
      let(:own) { model.create!(workspace: workspace, creator: admin, name: "Our own") }
      let(:second) { model.create!(workspace: workspace, creator: admin, name: "Our second") }
      let(:foreign) { model.create!(workspace: other_workspace, creator: other_workspace.owner, name: "Their secret") }

      define_method(:linked_ids) { |record| record.public_send(links).reload.map(&key) }

      # A row written before the check existed.
      define_method(:plant_foreign_link) { campaign.public_send(links).new(key => foreign.id).save!(validate: false) }

      it "accepts records of the workspace" do
        create_campaign(param => [own.id, second.id])

        expect(response).to have_http_status(:created)
        expect(related_ids(relationship.to_s)).to contain_exactly(own.id, second.id)
      end

      it "refuses another workspace's record, creating nothing and showing nothing of it" do
        expect { create_campaign(param => [own.id, foreign.id]) }.not_to change(Campaign, :count)

        expect_refused("was not found in this workspace")
        expect(response.body).not_to include(foreign.name)
      end

      it "refuses an id that matches nothing" do
        expect { create_campaign(param => [unknown_id]) }.not_to change(Campaign, :count)

        expect_refused("must exist")
      end

      it "refuses an id that is not a UUID" do
        expect { create_campaign(param => ["not-a-uuid"]) }.not_to change(Campaign, :count)

        expect_refused("must exist")
      end

      it "refuses another workspace's record on update and keeps the old links" do
        campaign.public_send(links).create!(key => own.id)

        update_campaign(campaign, { title: "Renamed", param => [second.id, foreign.id] })

        expect_refused("was not found in this workspace")
        expect(linked_ids(campaign)).to eq([own.id])
        expect(campaign.reload.title).not_to eq("Renamed")
      end

      it "replaces, keeps and clears links" do
        campaign.public_send(links).create!(key => own.id)

        update_campaign(campaign, { param => [own.id, second.id, second.id] })
        expect(linked_ids(campaign)).to contain_exactly(own.id, second.id)

        update_campaign(campaign, { param => [second.id.upcase] })
        expect(linked_ids(campaign)).to eq([second.id])

        update_campaign(campaign, { param => [] })
        expect(response).to have_http_status(:ok)
        expect(linked_ids(campaign)).to be_empty
      end

      it "does not show a record of another workspace that the campaign already links" do
        campaign.public_send(links).create!(key => own.id)
        plant_foreign_link

        get "#{base}/campaigns/#{campaign.id}", headers: headers

        expect(related_ids(relationship.to_s)).to eq([own.id])
        expect(response.body).not_to include(foreign.id)
        expect(response.body).not_to include(foreign.name)

        get "#{base}/campaigns", headers: headers

        expect(response.body).not_to include(foreign.id)
        expect(response.body).not_to include(foreign.name)
      end

      it "drops that link when the client saves the list it was shown" do
        campaign.public_send(links).create!(key => own.id)
        plant_foreign_link

        update_campaign(campaign, { param => [own.id] })

        expect(response).to have_http_status(:ok)
        expect(linked_ids(campaign)).to eq([own.id])
      end
    end
  end

  describe "the members of a foreign team or product" do
    it "are not accepted into the response through a campaign" do
      team = Team.create!(workspace: other_workspace, creator: other_workspace.owner, name: "Their secret")
      TeamMembership.create!(team: team, user: outsider)
      product = Product.create!(workspace: other_workspace, creator: other_workspace.owner, name: "Their product")
      ProductMembership.create!(product: product, user: outsider)

      create_campaign(team_ids: [team.id])
      expect_refused("was not found in this workspace")
      expect_no_trace_of_outsider

      create_campaign(product_ids: [product.id])
      expect_refused("was not found in this workspace")
      expect_no_trace_of_outsider
    end
  end

  describe "a campaign's assigned_user_ids" do
    let(:refusal) { "User is not an active member of this workspace" }

    it "accepts active members and notifies them once" do
      # A draft notifies nobody, so the campaign is created live.
      create_campaign(status: "active", assigned_user_ids: [colleague.id, colleague.id])

      expect(response).to have_http_status(:created)
      expect(related_ids("assigned_users")).to eq([colleague.id])
      expect(Notification.where(user: colleague).count).to eq(1)
    end

    it "refuses a person from another workspace, without showing or notifying them" do
      expect { create_campaign(assigned_user_ids: [colleague.id, outsider.id]) }.not_to change(Campaign, :count)

      expect_refused(refusal)
      expect_no_trace_of_outsider
      expect(Notification.where(user: colleague)).to be_empty
    end

    it "refuses an id that matches nobody" do
      expect { create_campaign(assigned_user_ids: [unknown_id]) }.not_to change(Campaign, :count)

      expect_refused("User must exist")
    end

    it "refuses an id that is not a UUID" do
      expect { create_campaign(assigned_user_ids: ["not-a-uuid"]) }.not_to change(Campaign, :count)

      expect_refused("User must exist")
    end

    %i[inactive pending].each do |status|
      it "refuses a member who is #{status}" do
        person = member("#{status}@ours.example", status: status)

        expect { create_campaign(assigned_user_ids: [person.id]) }.not_to change(Campaign, :count)

        expect_refused(refusal)
      end
    end

    it "refuses a person from another workspace on update and keeps the assignments" do
      campaign.campaign_assignments.create!(user: colleague)

      update_campaign(campaign, { assigned_user_ids: [outsider.id] })

      expect_refused(refusal)
      expect(campaign.campaign_assignments.reload.map(&:user_id)).to eq([colleague.id])
      expect_no_trace_of_outsider
    end

    it "keeps someone who has since left when the list is saved again" do
      campaign.campaign_assignments.create!(user: colleague)
      colleague.membership_for(workspace).destroy!
      newcomer = member("newcomer@ours.example")

      update_campaign(campaign, { assigned_user_ids: [colleague.id, newcomer.id] })

      expect(response).to have_http_status(:ok)
      expect(campaign.campaign_assignments.reload.map(&:user_id)).to contain_exactly(colleague.id, newcomer.id)
    end

    it "refuses an inactive member on the assignments endpoint too" do
      person = member("inactive@ours.example", status: :inactive)

      post "#{base}/campaigns/#{campaign.id}/assignments", params: { user_id: person.id },
                                                           headers: headers, as: :json

      expect_refused(refusal)
      expect(campaign.campaign_assignments.count).to eq(0)
      expect(Notification.where(user: person)).to be_empty
    end
  end

  describe "the assistant's campaign tools" do
    let(:own_team) { Team.create!(workspace: workspace, creator: admin, name: "Our own") }
    let(:foreign_team) { Team.create!(workspace: other_workspace, creator: other_workspace.owner, name: "Their secret") }
    let(:registry) { Ai::AvatarToolRegistry.registry_for(user: admin, workspace: workspace) }
    let(:dispatcher) { Ai::AvatarTools.new(workspace: workspace, user: admin) }

    def plant_foreign_links
      campaign.campaign_teams.new(team: foreign_team).save!(validate: false)
      { campaign_icps: [ICP, :icp], campaign_industries: [Industry, :industry] }.each do |links, (model, name)|
        record = model.create!(workspace: other_workspace, creator: other_workspace.owner, name: "Their secret")
        campaign.public_send(links).new(name => record).save!(validate: false)
      end
    end

    it "creates a campaign for a team of the workspace" do
      result = registry.find("create_campaign").call(title: "Launch", team_id: own_team.id)

      expect(result).to include(success: true)
      expect(workspace.campaigns.sole.teams).to eq([own_team])
    end

    [["a foreign team", -> { foreign_team.id }], ["an unknown team", -> { unknown_id }]].each do |label, id|
      it "creates nothing for #{label}" do
        team_id = instance_exec(&id)

        result = registry.find("create_campaign").call(title: "Launch", team_id: team_id)

        expect(result).to include(success: false)
        expect(result[:errors]).to be_present
        expect(Campaign.count).to eq(0)
      end

      it "creates nothing for #{label} through the older dispatcher" do
        team_id = instance_exec(&id)

        result = dispatcher.execute("create_campaign", { "title" => "Launch", "team_id" => team_id })

        expect(result).to include(success: false)
        expect(Campaign.count).to eq(0)
      end
    end

    it "do not name another workspace's records that a campaign already links" do
      plant_foreign_links

      [registry.find("get_campaigns").call({}), dispatcher.execute("get_campaigns", {})].each do |result|
        expect(result[:campaigns].sole).to include(teams: [], icps: [], industries: [])
      end
    end
  end

  describe "campaign post generation" do
    let(:captured) { Class.new(StandardError) }

    it "leaves another workspace's records that a campaign already links out of the prompt" do
      product = Product.create!(workspace: other_workspace, creator: other_workspace.owner, name: "Their product")
      icp = ICP.create!(workspace: other_workspace, creator: other_workspace.owner, name: "Their buyer")
      industry = Industry.create!(workspace: other_workspace, creator: other_workspace.owner, name: "Their field")
      campaign.campaign_products.new(product: product).save!(validate: false)
      campaign.campaign_icps.new(icp: icp).save!(validate: false)
      campaign.campaign_industries.new(industry: industry).save!(validate: false)
      service = Ai::CampaignGenerationService.new
      variables = nil
      allow(service).to receive(:check_quota!)
      allow(service).to receive(:campaign_prompt) do |_key, _template, vars|
        variables = vars
        raise captured
      end

      expect do
        service.generate_for_campaign(campaign: campaign, snippet_body: "Hi", is_dm: false, platform: "linkedin",
                                      user: admin, workspace: workspace)
      end.to raise_error(captured)

      expect(variables).to include(product_name: "Not specified", target_icps: "Not specified",
                                   target_industries: "Not specified")
    end
  end
end
