# frozen_string_literal: true

# Signed requests as Slack sends them. Include it in a spec and call
# stub_slack_env first.
module SlackHelpers
  def stub_slack_env
    stub_const("ENV", ENV.to_h.merge("SLACK_SIGNING_SECRET" => "signing-secret", "FRONTEND_URL" => "https://app.test"))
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

  def message_action(text, response_url:)
    { type: "message_action", callback_id: "save_as_draft", team: { id: "T1" },
      message: { text: text }, response_url: response_url }
  end
end
