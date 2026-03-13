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
      expect {
        create_event(valid_params)
      }.to change(CalendarEvent, :count).by(4)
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
end
