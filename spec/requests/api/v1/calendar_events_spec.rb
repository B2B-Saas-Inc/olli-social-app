# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Api::V1::CalendarEvents", type: :request do
  let(:workspace) { create(:workspace) }
  let(:owner)     { workspace.owner }
  let(:headers)   { auth_headers_for(owner) }
  let(:base_url)  { "/v1/workspaces/#{workspace.slug}/calendar_events" }

  def create_event(params, hdrs = headers)
    post base_url, params: params, headers: hdrs
  end

  def update_event(id, params, scope: nil, hdrs: headers)
    body = { calendar_event: params }
    body[:recurrence_scope] = scope if scope
    patch "#{base_url}/#{id}", params: body, headers: hdrs
  end

  def delete_event(id, scope: nil, hdrs: headers)
    body = scope ? { recurrence_scope: scope } : {}
    delete "#{base_url}/#{id}", params: body, headers: hdrs
  end

  # What the web app loads when someone follows a notification to one event
  describe "GET /calendar_events/:id" do
    it "carries the account's picture" do
      account = create(:social_account, workspace: workspace, user: owner, avatar_url: "https://img.example.com/a.jpg")
      event = create(:calendar_event, workspace: workspace, user: owner, social_account: account, content: "Hi")

      get "#{base_url}/#{event.id}", headers: headers

      expect(response.parsed_body.dig("data", "attributes", "social_account", "avatar_url")).to eq("https://img.example.com/a.jpg")
    end

    it "returns the event with its assignee and campaign" do
      assignee = create(:workspace_membership, workspace: workspace).user
      campaign = create(:campaign, workspace: workspace)
      event = create(:calendar_event, workspace: workspace, user: owner, assigned_to: assignee, campaign: campaign)

      get "#{base_url}/#{event.id}", headers: headers

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig("data", "attributes", "assigned_to", "id")).to eq(assignee.id)
      expect(response.parsed_body.dig("included", 0)).to include("type" => "campaign", "id" => campaign.id)
    end
  end

  describe "POST /calendar_events (recurring)" do
    let(:valid_params) do
      {
        calendar_event: {
          title: "Weekly sync",
          scheduled_for: "2026-04-01T09:00:00Z",
          platform: "linkedin",
          recurrence: {
            frequency: "weekly",
            interval: 1,
            end_type: "after_occurrences",
            occurrences: 4
          }
        }
      }
    end

    it "creates 4 calendar events linked to a RecurrenceSeries" do
      expect do
        create_event(valid_params)
      end.to change(CalendarEvent, :count).by(4)
                                          .and change(RecurrenceSeries, :count).by(1)

      expect(response).to have_http_status(:created)
    end

    it "returns the first occurrence (index 0)" do
      create_event(valid_params)
      attrs = response.parsed_body.dig("data", "attributes")
      expect(attrs["occurrence_index"]).to eq(0)
      expect(attrs["recurrence"]["frequency"]).to eq("weekly")
    end

    it "sets user_id on all created events" do
      create_event(valid_params)
      series = RecurrenceSeries.last
      expect(series.calendar_events.pluck(:user_id).uniq).to eq([owner.id])
    end

    it "returns 422 with invalid recurrence params" do
      params = valid_params.deep_merge(calendar_event: { recurrence: { frequency: "hourly" } })
      create_event(params)
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body.dig("error", "code")).to eq("invalid_recurrence")
    end

    it "returns 422 when ends_on is before scheduled_for" do
      params = valid_params.deep_merge(
        calendar_event: {
          recurrence: { end_type: "by_date", occurrences: nil, ends_on: "2026-03-31" }
        }
      )
      create_event(params)
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body.dig("error", "code")).to eq("invalid_recurrence")
    end

    it "fires a PostHog content_scheduled event with is_recurring and occurrence_count" do
      captured = nil
      allow(PosthogService).to receive(:capture) { |**args| captured = args }
      create_event(valid_params)
      expect(captured).not_to be_nil
      expect(captured[:event]).to eq("content_scheduled")
      expect(captured[:properties][:is_recurring]).to be true
      expect(captured[:properties][:occurrence_count]).to eq(4)
    end

    context "without recurrence params" do
      it "creates a single event with no series" do
        params = { calendar_event: { title: "One-off", scheduled_for: "2026-04-01T09:00:00Z", platform: "linkedin" } }
        expect { create_event(params) }.to change(CalendarEvent, :count).by(1)
                                       .and change(RecurrenceSeries, :count).by(0)
        expect(response.parsed_body.dig("data", "attributes", "recurrence_series_id")).to be_nil
      end
    end
  end

  describe "PATCH /calendar_events/:id (recurring)" do
    let!(:series) { create(:recurrence_series, workspace: workspace, occurrences: 4) }
    let!(:events) do
      (0..3).map do |i|
        create(:calendar_event, workspace: workspace, user: owner,
                                recurrence_series: series, occurrence_index: i,
                                scheduled_for: (i + 1).weeks.from_now, title: "Original")
      end
    end
    let(:target) { events[1] } # index 1

    it "returns 422 when recurrence_scope is missing for a recurring event" do
      update_event(target.id, { title: "New title" })
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body.dig("error", "code")).to eq("missing_recurrence_scope")
    end

    context "scope: this" do
      it "updates only the targeted event" do
        update_event(target.id, { title: "Updated" }, scope: "this")
        expect(response).to have_http_status(:ok)
        expect(target.reload.title).to eq("Updated")
        expect(events[0].reload.title).to eq("Original")
        expect(events[2].reload.title).to eq("Original")
      end
    end

    context "scope: this_and_future" do
      it "updates index >= target and leaves earlier events unchanged" do
        update_event(target.id, { title: "Future" }, scope: "this_and_future")
        expect(response).to have_http_status(:ok)
        expect(events[0].reload.title).to eq("Original")
        expect(events[1].reload.title).to eq("Future")
        expect(events[2].reload.title).to eq("Future")
        expect(events[3].reload.title).to eq("Future")
      end

      it "does NOT propagate scheduled_for to other events" do
        original_time_2 = events[2].reload.scheduled_for
        update_event(target.id, { title: "Future", scheduled_for: "2030-01-01T09:00:00Z" },
                     scope: "this_and_future")
        expect(events[1].reload.scheduled_for.year).to eq(2030)
        expect(events[2].reload.scheduled_for).to be_within(1.second).of(original_time_2)
      end
    end

    context "scope: all" do
      it "updates all events in the series" do
        update_event(target.id, { title: "All updated" }, scope: "all")
        events.each { |e| expect(e.reload.title).to eq("All updated") }
      end
    end

    context "this_and_future from index 0 (= all)" do
      it "updates all events" do
        update_event(events[0].id, { title: "From zero" }, scope: "this_and_future")
        events.each { |e| expect(e.reload.title).to eq("From zero") }
      end
    end

    context "non-recurring event" do
      let!(:plain) { create(:calendar_event, workspace: workspace, user: owner, title: "Plain") }

      it "ignores recurrence_scope and updates normally" do
        update_event(plain.id, { title: "Updated plain" }, scope: "all")
        expect(plain.reload.title).to eq("Updated plain")
      end
    end

    context "notify_assignee on bulk assignment change" do
      let!(:assignee) do
        u = create(:user)
        create(:workspace_membership, user: u, workspace: workspace, role: :member, status: :active)
        u
      end

      it "sends one notification to the new assignee when assigned_to_id changes" do
        expect(NotificationService).to receive(:new).with(workspace: workspace).and_call_original
        update_event(target.id, { assigned_to_id: assignee.id }, scope: "this_and_future")
        expect(response).to have_http_status(:ok)
      end
    end
  end

  describe "DELETE /calendar_events/:id (recurring)" do
    let!(:series) { create(:recurrence_series, workspace: workspace, occurrences: 4) }
    let!(:events) do
      (0..3).map do |i|
        create(:calendar_event, workspace: workspace, user: owner,
                                recurrence_series: series, occurrence_index: i,
                                scheduled_for: (i + 1).weeks.from_now)
      end
    end
    let(:target) { events[2] } # index 2

    it "returns 422 when recurrence_scope is missing" do
      delete_event(target.id)
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body.dig("error", "code")).to eq("missing_recurrence_scope")
    end

    it "returns 422 for a recurrence_scope it does not know, and deletes nothing" do
      expect { delete_event(target.id, scope: "everything") }.not_to change(CalendarEvent, :count)
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body.dig("error", "code")).to eq("invalid_recurrence_scope")
      expect(RecurrenceSeries.exists?(series.id)).to be true
    end

    it "returns 422 for an unknown recurrence_scope on an update, and changes nothing" do
      update_event(target.id, { title: "Changed" }, scope: "everything")
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body.dig("error", "code")).to eq("invalid_recurrence_scope")
      expect(target.reload.title).not_to eq("Changed")
    end

    it "refuses to delete a series while one of its posts is being published, and deletes nothing" do
      events[3].update_columns(status: CalendarEvent.statuses[:publishing])

      expect { delete_event(target.id, scope: "all") }.not_to change(CalendarEvent, :count)
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body.dig("error", "code")).to eq("POST_LOCKED")
      expect(RecurrenceSeries.exists?(series.id)).to be true
    end

    it "refuses this and future occurrences while one of them is processing, keeping the past ones in the series" do
      events[3].update_columns(status: CalendarEvent.statuses[:processing])

      expect { delete_event(target.id, scope: "this_and_future") }.not_to change(CalendarEvent, :count)
      expect(response.parsed_body.dig("error", "code")).to eq("POST_LOCKED")
      expect(events[0].reload.recurrence_series_id).to eq(series.id)
    end

    it "deletes one occurrence while another in the series is being published" do
      events[3].update_columns(status: CalendarEvent.statuses[:publishing])

      expect { delete_event(target.id, scope: "this") }.to change(CalendarEvent, :count).by(-1)
      expect(response).to have_http_status(:ok)
    end

    context "scope: this" do
      it "destroys only the targeted event" do
        expect { delete_event(target.id, scope: "this") }
          .to change(CalendarEvent, :count).by(-1)
        expect(response).to have_http_status(:ok)
        expect(RecurrenceSeries.exists?(series.id)).to be true
        expect(events[0].reload).to be_persisted
      end
    end

    context "scope: all" do
      it "destroys the series and all events" do
        expect { delete_event(target.id, scope: "all") }
          .to change(CalendarEvent, :count).by(-4)
          .and change(RecurrenceSeries, :count).by(-1)
        expect(response).to have_http_status(:ok)
      end
    end

    context "scope: this_and_future (Branch A — past events exist)" do
      it "destroys future events, detaches past events, destroys series" do
        delete_event(target.id, scope: "this_and_future")
        expect(response).to have_http_status(:ok)

        expect(CalendarEvent.exists?(events[2].id)).to be false
        expect(CalendarEvent.exists?(events[3].id)).to be false

        [events[0], events[1]].each do |e|
          e.reload
          expect(e.recurrence_series_id).to be_nil
          expect(e.occurrence_index).to be_nil
        end

        expect(RecurrenceSeries.exists?(series.id)).to be false
      end
    end

    context "scope: this_and_future from index 0 (Branch B)" do
      it "destroys the series and all events via cascade" do
        expect { delete_event(events[0].id, scope: "this_and_future") }
          .to change(CalendarEvent, :count).by(-4)
          .and change(RecurrenceSeries, :count).by(-1)
      end
    end

    context "non-recurring event" do
      let!(:plain) { create(:calendar_event, workspace: workspace, user: owner) }

      it "destroys normally without requiring recurrence_scope" do
        expect { delete_event(plain.id) }.to change(CalendarEvent, :count).by(-1)
        expect(response).to have_http_status(:ok)
      end
    end
  end
end
