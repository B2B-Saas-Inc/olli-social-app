# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Creating drafts from Slack", type: :request do
  let(:workspace) { create(:workspace) }
  let(:response_url) { "https://hooks.slack.test/response" }
  let(:null_byte_refusal) { { "error" => { "code" => "BAD_REQUEST", "message" => "Request contains a null byte." } } }
  let(:payload_refusal) { { "error" => { "code" => "BAD_REQUEST", "message" => "payload must be a JSON object." } } }

  before do
    stub_const("ENV", ENV.to_h.merge("SLACK_SIGNING_SECRET" => "signing-secret", "FRONTEND_URL" => "https://app.test"))
    create(:integration, workspace: workspace, user: workspace.owner, platform: "slack",
                         platform_settings: { "team_id" => "T1" })
  end

  def signed_post(path, params, secret: "signing-secret", query: nil)
    body = URI.encode_www_form(params)
    timestamp = Time.current.to_i.to_s
    signature = OpenSSL::HMAC.hexdigest("SHA256", secret, "v0:#{timestamp}:#{body}")

    post [path, query].compact.join("?"), params: body, headers: {
      "Content-Type" => "application/x-www-form-urlencoded",
      "X-Slack-Request-Timestamp" => timestamp,
      "X-Slack-Signature" => "v0=#{signature}"
    }
  end

  def command(text, **)
    signed_post("/v1/integrations/slack/commands",
                { command: "/olli", text: text, team_id: "T1", user_id: "U1" }, **)
  end

  def interact(payload, **)
    signed_post("/v1/integrations/slack/interactive",
                { payload: payload.is_a?(String) ? payload : payload.to_json }, **)
  end

  def modal_submission(content, platform: "twitter")
    values = { content_block: { content: { value: content } } }
    values[:platform_block] = { platform: { selected_option: { value: platform } } } if platform

    { type: "view_submission", team: { id: "T1" },
      view: { callback_id: "schedule_post_modal", state: { values: values } } }
  end

  def message_action(text)
    { type: "message_action", callback_id: "save_as_draft", team: { id: "T1" },
      message: { text: text }, response_url: response_url }
  end

  def expect_refusal(body)
    expect(response).to have_http_status(:bad_request)
    expect(response.parsed_body).to eq(body)
    expect(Draft.count).to eq(0)
  end

  describe "/olli schedule" do
    it "creates a draft for the connection's workspace and member" do
      command("schedule Shipping on Friday")

      draft = Draft.sole
      expect(draft).to have_attributes(workspace: workspace, user: workspace.owner,
                                       content: "Shipping on Friday", platform: "linkedin")
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig("blocks", 0, "text", "text")).to start_with("Draft created!")
      expect(response.parsed_body.dig("blocks", 2, "elements", 0, "url")).to eq("https://app.test/drafts/#{draft.id}")
    end

    it "refuses a null byte in the text" do
      command("schedule Shipping\u0000 on Friday")

      expect_refusal(null_byte_refusal)
    end

    # The command parser's strip would remove this one and save what is left.
    it "refuses a null byte at the end of the text" do
      command("schedule Shipping on Friday\u0000")

      expect_refusal(null_byte_refusal)
    end

    # The signature covers the body, but a query parameter replaces the body's.
    it "refuses a null byte that arrives in the query string" do
      command("schedule Shipping on Friday", query: "text=schedule+a%00b")

      expect_refusal(null_byte_refusal)
    end

    it "answers a bad signature before looking for a null byte" do
      command("schedule a\u0000b", secret: "wrong")

      expect(response).to have_http_status(:unauthorized)
      expect(Draft.count).to eq(0)
    end
  end

  describe "the create-draft modal" do
    it "creates a draft on the chosen platform" do
      interact(modal_submission("From the modal"))

      expect(response).to have_http_status(:ok)
      expect(Draft.sole).to have_attributes(workspace: workspace, user: workspace.owner,
                                            content: "From the modal", platform: "twitter")
    end

    it "creates a LinkedIn draft when no platform is chosen" do
      interact(modal_submission("From the modal", platform: nil))

      expect(response).to have_http_status(:ok)
      expect(Draft.sole.platform).to eq("linkedin")
    end

    it "refuses a null byte in the content" do
      interact(modal_submission("From\u0000 the modal"))

      expect_refusal(null_byte_refusal)
    end
  end

  describe "saving a message as a draft" do
    let!(:reply) { stub_request(:post, response_url).to_return(status: 200) }

    it "creates a draft and tells the person" do
      interact(message_action("Worth posting"))

      expect(response).to have_http_status(:ok)
      expect(Draft.sole).to have_attributes(workspace: workspace, user: workspace.owner,
                                            content: "Worth posting", platform: "linkedin")
      expect(reply.with(body: hash_including("text" => "Message saved as a draft in olli!"))).to have_been_requested
    end

    it "refuses a null byte in the message, without saying it was saved" do
      interact(message_action("Worth\u0000 posting"))

      expect_refusal(null_byte_refusal)
      expect(reply).not_to have_been_requested
    end

    it "answers 422 for a message with no text" do
      interact(message_action(""))

      expect(response).to have_http_status(:unprocessable_content)
      expect(Draft.count).to eq(0)
      expect(reply).not_to have_been_requested
    end
  end

  describe "a signed interactive request without a usable payload" do
    {
      "text that is not JSON" => { payload: "not json" },
      "an empty payload" => { payload: "" },
      "a literal null byte, which JSON does not allow" => { payload: "{\"type\":\"a\u0000b\"}" },
      "a JSON array" => { payload: "[]" },
      "a JSON string" => { payload: '"view_submission"' },
      "a JSON number" => { payload: "1" },
      "JSON null" => { payload: "null" },
      "no payload" => { other: "x" },
      "a payload sent as nested fields" => { "payload[type]" => "view_submission" }
    }.each do |description, params|
      it "answers 400 for #{description}" do
        signed_post("/v1/integrations/slack/interactive", params)

        expect_refusal(payload_refusal)
      end
    end

    it "answers a bad signature before reading the payload" do
      interact("not json", secret: "wrong")

      expect(response).to have_http_status(:unauthorized)
    end
  end
end
