# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Enrichment webhook", type: :request do
  include ActiveJob::TestHelper

  let(:secret) { "enrichment_test_secret" }
  let(:other_workspace) { create(:workspace) }
  let(:workspace) { create(:workspace) }
  let(:pixel) { PixelConfig.create!(workspace: workspace, domain: "example.com") }

  before do
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with("ENRICHMENT_WEBHOOK_SECRET", nil).and_return(secret)
  end

  def deliver(payload, query: {}, signed_with: secret)
    body = payload.to_json
    path = "/v1/webhooks/enrichment"
    path += "?#{query.to_query}" if query.any?

    perform_enqueued_jobs do
      post path, params: body, headers: {
        "Content-Type" => "application/json",
        "X-Webhook-Signature" => OpenSSL::HMAC.hexdigest("SHA256", signed_with, body)
      }
    end
  end

  def session_in(owner, **attributes)
    VisitorSession.create!(workspace: owner, visitor_id: "v_shared", **attributes)
  end

  # The other workspace's row is made first, so an unscoped lookup finds it.
  {
    "visitor_id" => { visitor_id: "v_shared" },
    "email" => { email: "ada@example.com" }
  }.each do |key, match|
    context "when two workspaces have a session with the same #{key}" do
      let!(:theirs) { session_in(other_workspace, **match.except(:visitor_id)) }
      let!(:ours) { session_in(workspace, **match.except(:visitor_id)) }
      let(:payload) { match.merge(company: "Analytical Engines", job_title: "Analyst", seniority: "senior") }

      def expect_enriched_ours_only
        expect(response).to have_http_status(:ok)
        expect(ours.reload).to have_attributes(company: "Analytical Engines", job_title: "Analyst")
        expect(ours.enrichment_data).to include("seniority" => "senior")
        expect(ours.enrichment_data.keys).not_to include("pixel_id", "email", "visitor_id")
        expect(theirs.reload).to have_attributes(company: nil, job_title: nil, enrichment_data: {}, enriched_at: nil)
      end

      it "enriches the one in the workspace of the pixel named in the URL" do
        deliver(payload, query: { pixel_id: pixel.pixel_id })

        expect_enriched_ours_only
      end

      it "enriches the one in the workspace of the pixel named in the payload" do
        deliver(payload.merge(pixel_id: pixel.pixel_id))

        expect_enriched_ours_only
      end

      it "enriches neither when nothing names a workspace" do
        deliver(payload)

        expect(response).to have_http_status(:unprocessable_content)
        expect([theirs.reload, ours.reload].map(&:enriched_at)).to all(be_nil)
      end
    end
  end

  context "when only another workspace has a matching session" do
    let!(:theirs) { session_in(other_workspace, email: "ada@example.com") }

    it "leaves it alone" do
      deliver({ email: "ada@example.com", company: "Analytical Engines" }, query: { pixel_id: pixel.pixel_id })

      expect(response).to have_http_status(:ok)
      expect(theirs.reload).to have_attributes(company: nil, enriched_at: nil)
    end
  end

  describe "a pixel that cannot name a workspace" do
    let!(:ours) { session_in(workspace) }
    let(:payload) { { visitor_id: "v_shared", company: "Analytical Engines" } }

    def expect_refused
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.dig("error", "code")).to eq("unknown_pixel")
      expect(ours.reload.enriched_at).to be_nil
    end

    it "is refused when unknown" do
      deliver(payload, query: { pixel_id: "px_unknown" })

      expect_refused
    end

    it "is refused when inactive" do
      pixel.update!(is_active: false)

      deliver(payload, query: { pixel_id: pixel.pixel_id })

      expect_refused
    end

    it "is refused when the URL and the payload disagree" do
      theirs = PixelConfig.create!(workspace: other_workspace, domain: "example.org")

      deliver(payload.merge(pixel_id: theirs.pixel_id), query: { pixel_id: pixel.pixel_id })

      expect_refused
    end
  end

  it "rejects a bad signature before looking at the pixel" do
    ours = session_in(workspace)

    deliver({ visitor_id: "v_shared", company: "Analytical Engines" },
            query: { pixel_id: pixel.pixel_id }, signed_with: "wrong")

    expect(response).to have_http_status(:unauthorized)
    expect(ours.reload.enriched_at).to be_nil
  end

  # Postgres cannot store a null byte, so the job could only fail after the
  # provider had been told 200.
  describe "a signed payload with a null byte" do
    let!(:ours) { session_in(workspace, email: "ada@example.com") }
    let(:payload) { { email: "ada@example.com", company: "Analytical Engines" } }

    def expect_refused
      expect(response).to have_http_status(:bad_request)
      expect(response.parsed_body["error"]).to eq("code" => "bad_request", "message" => "Payload contains a null byte")
      expect(enqueued_jobs).to be_empty
      expect(performed_jobs).to be_empty
      expect(ours.reload).to have_attributes(email: "ada@example.com", company: nil, enrichment_data: {}, enriched_at: nil)
    end

    {
      "in the email it matches on" => { email: "ada@example.com\u0000" },
      "in the visitor_id it matches on" => { email: nil, visitor_id: "v_shared\u0000" },
      "in the company" => { company: "Analytical\u0000Engines" },
      "in the linkedin_url" => { linkedin_url: "https://linkedin.com/in/ada\u0000" },
      "in the job_title" => { job_title: "Analyst\u0000" },
      "in a field kept in enrichment_data" => { note: "a\u0000b" },
      "nested in a field" => { history: [{ note: "a\u0000b" }] },
      "in a key" => { "a\u0000b" => "note" },
      "in the pixel_id" => { pixel_id: "px_\u0000" }
    }.each do |where, fields|
      it "is refused when it is #{where}" do
        deliver(payload.merge(fields), query: { pixel_id: pixel.pixel_id })

        expect_refused
      end
    end

    it "is refused when it is in the pixel_id named in the URL" do
      deliver(payload, query: { pixel_id: "#{pixel.pixel_id}\u0000" })

      expect_refused
    end

    it "is answered as unsigned when the signature is wrong" do
      deliver(payload.merge(note: "a\u0000b"), query: { pixel_id: pixel.pixel_id }, signed_with: "wrong")

      expect(response).to have_http_status(:unauthorized)
    end
  end

  it "rejects a payload that is not a JSON object" do
    deliver([{ visitor_id: "v_shared" }], query: { pixel_id: pixel.pixel_id })

    expect(response).to have_http_status(:bad_request)
  end

  # Jobs queued by the previous release carry no pixel.
  it "drops a job that names no pixel" do
    ours = session_in(workspace)

    EnrichmentWebhookJob.perform_now(payload: { "visitor_id" => "v_shared", "company" => "X" }, provider: "unknown")

    expect(ours.reload.enriched_at).to be_nil
  end
end
