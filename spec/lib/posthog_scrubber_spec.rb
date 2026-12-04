# frozen_string_literal: true

require "rails_helper"

RSpec.describe PosthogScrubber do
  def record(body, attributes = {})
    { severity: :info, body: body, attributes: attributes }
  end

  it "removes query strings, email addresses and credentials from logs" do
    sent = described_class.log_record(
      record('Started GET "/v1/ai/avatar/chat_stream?message=our+plan" for jane@example.com Bearer abc.def.ghi',
             "url.full" => "https://api.ollisocial.com/v1/auth/confirm?confirmation_token=xyz")
    )

    expect(sent[:body]).not_to include("our+plan", "jane@example.com", "abc.def.ghi")
    expect(sent[:attributes]["url.full"]).to eq("https://api.ollisocial.com/v1/auth/confirm?[filtered]")
  end

  it "drops request parameters and health checks" do
    expect(described_class.log_record(record('  Parameters: {"message"=>"hi"}'))).to be_nil
    expect(described_class.log_record(record("Completed 200 OK", "url.path" => "/up"))).to be_nil
    expect(described_class.log_record(record('Started GET "/up" for 127.0.0.1'))).to be_nil
    job = record("Rails job lifecycle event", "rails.job.class" => "PosthogEventJob")
    expect(described_class.log_record(job)).to be_nil
    sent = described_class.log_record(record("done", "rails.params" => '{"content":"x"}', "rails.action" => "create"))
    expect(sent[:attributes]).to eq("rails.action" => "create")
  end

  it "keeps tokens quoted in an error message out of the exception" do
    message = "the server responded with status 400 for GET https://graph.test/refresh?access_token=SECRET"
    event = described_class.event({ event: "$exception", properties: { "$exception_list" => [{ "value" => message }] } })

    expect(event[:properties]["$exception_list"].first["value"]).to end_with("https://graph.test/refresh?[filtered]")
  end

  it "removes visitor addresses from request lines and pixel errors" do
    sent = described_class.log_record(record('Started GET "/v1/campaigns" for 203.0.113.9 at 2026-12-04'))
    expect(sent[:body]).to eq('Started GET "/v1/campaigns" at 2026-12-04')

    properties = { "$current_url" => "https://api.test/v1/pixel/collect", "$ip" => "203.0.113.9" }
    expect(described_class.event({ event: "$exception", properties: properties })[:properties]).not_to have_key("$ip")
  end

  it "strips query strings from exception URLs" do
    event = described_class.event({ event: "$exception", properties: { "$current_url" => "https://x.test/a?token=1" } })

    expect(event[:properties]["$current_url"]).to eq("https://x.test/a?[filtered]")
  end
end
