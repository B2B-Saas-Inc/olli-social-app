# frozen_string_literal: true

require "rails_helper"

# The /support page reaches PostHog Support through the /ingest proxy, with
# posthog-js calling the support widget API.
RSpec.describe "PostHog proxy: support API", type: :request do
  let(:widget) { "https://us.i.posthog.com/api/conversations/v1/widget" }
  let(:headers) do
    { "X-Conversations-Token" => "widget-token", "Origin" => "https://app.ollisocial.com" }
  end

  it "forwards a ticket list request with the widget token and the page's origin" do
    upstream = stub_request(:get, "#{widget}/tickets")
               .with(query: { "widget_session_id" => "abc" }, headers: headers)
               .to_return(status: 200, body: '{"count":0,"results":[]}', headers: { "Content-Type" => "application/json" })

    get "/ingest/api/conversations/v1/widget/tickets?widget_session_id=abc", headers: headers

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to eq("count" => 0, "results" => [])
    expect(upstream).to have_been_requested
  end

  it "forwards a new message with its body" do
    body = { widget_session_id: "abc", message: "Help" }.to_json
    upstream = stub_request(:post, "#{widget}/message")
               .with(body: body, headers: headers)
               .to_return(status: 200, body: "{}")

    post "/ingest/api/conversations/v1/widget/message",
         params: body, headers: headers.merge("Content-Type" => "application/json")

    expect(response).to have_http_status(:ok)
    expect(upstream).to have_been_requested
  end

  it "forwards reading a thread and marking it read" do
    ticket = "0199b9a4-1111-7000-8000-000000000001"
    read = stub_request(:get, "#{widget}/messages/#{ticket}").to_return(status: 200, body: "{}")
    mark = stub_request(:post, "#{widget}/messages/#{ticket}/read").to_return(status: 200, body: "{}")

    get "/ingest/api/conversations/v1/widget/messages/#{ticket}", headers: headers
    post "/ingest/api/conversations/v1/widget/messages/#{ticket}/read", headers: headers

    expect(read).to have_been_requested
    expect(mark).to have_been_requested
  end

  it "passes the app's credentials to nobody" do
    upstream = stub_request(:get, "#{widget}/tickets").to_return(status: 200, body: "{}")

    get "/ingest/api/conversations/v1/widget/tickets",
        headers: headers.merge("Authorization" => "Bearer secret", "Cookie" => "session=secret")

    expect(upstream.with { |req| req.headers.keys.none? { |k| %w[Authorization Cookie].include?(k) } })
      .to have_been_requested
  end

  it "sends the widget token only with support requests" do
    upstream = stub_request(:post, "https://us.i.posthog.com/e").to_return(status: 200, body: "{}")

    post "/ingest/e/", params: "{}", headers: headers.merge("Content-Type" => "application/json")

    expect(upstream.with { |req| !req.headers.key?("X-Conversations-Token") && !req.headers.key?("Origin") })
      .to have_been_requested
  end

  %w[
    api/projects
    api/conversations/v1/widget
    api/conversations/v1/tickets
    api/conversations/v1/widgetx/tickets
    api/conversations/v1/widget/../../../projects
    api/conversations/v1/widget/%2e%2e/%2e%2e/%2e%2e/projects
    api/conversations/v1/widget/tickets.json
  ].each do |path|
    it "refuses #{path}" do
      get "/ingest/#{path}", headers: headers

      expect(response).to have_http_status(:forbidden)
    end
  end

  describe "logging" do
    let(:filter) { ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters) }

    it "keeps the session ID, the message and who sent it out of the logs" do
      logged = filter.filter(
        "widget_session_id" => "abc", "message" => "Help", "traits" => { "name" => "Ada", "email" => "ada@example.com" }
      )

      expect(logged).to eq(
        "widget_session_id" => "[FILTERED]", "message" => "[FILTERED]",
        "traits" => { "name" => "[FILTERED]", "email" => "[FILTERED]" }
      )
    end

    # Active Record filters each SQL bind it logs this way
    it "filters a single value, which comes without params" do
      expect(filter.filter_param("name", "Spring")).to eq("Spring")
    end

    it "leaves the same parameter names alone in other requests" do
      expect(filter.filter("message" => "Help", "name" => "Spring")).to eq("message" => "Help", "name" => "Spring")
    end
  end
end
