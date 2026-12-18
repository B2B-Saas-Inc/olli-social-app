# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Admin prompt evals", type: :request do
  include ActiveJob::TestHelper

  let(:admin) { create(:user, :superadmin) }
  let(:name) { "agent_writer_linkedin" }

  before do
    allow(Ai::Jev).to receive(:enabled?).and_return(true)
    allow(PosthogPromptsService).to receive(:released) do |prompt|
      prompt == name ? { "template" => "v3", "version" => 3 } : nil
    end
    allow(PosthogPromptsService).to receive(:version) { |_n, number| { "template" => "v#{number}", "version" => number } }
  end

  it "lists the evals and which version each writer prompt gets", :aggregate_failures do
    PromptEval.create!(prompt_name: name, version: 2, status: "accepted", accepted_at: Time.current)
    get "/v1/admin/prompt_evals", headers: auth_headers_for(admin)

    expect(response).to have_http_status(:ok)
    prompts = response.parsed_body["prompts"]
    expect(prompts).to include({ "name" => name, "released_version" => 3, "served_version" => 2 })
    expect(response.parsed_body["data"].first).to include("prompt_name" => name, "version" => 2, "status" => "accepted")
  end

  it "starts an eval of the released version and lets a person accept a failed one", :aggregate_failures do
    PromptEval.create!(prompt_name: name, version: 2, status: "accepted", accepted_at: Time.current)
    expect { post "/v1/admin/prompt_evals", params: { prompt_name: name }, headers: auth_headers_for(admin) }
      .to have_enqueued_job(Agents::PromptEvalJob)
    expect(response).to have_http_status(:created)
    record = PromptEval.find(response.parsed_body.dig("data", "id"))

    post "/v1/admin/prompt_evals/#{record.id}/accept", headers: auth_headers_for(admin)
    expect(response).to have_http_status(:unprocessable_content)

    record.update!(status: "failed", finished_at: Time.current)
    post "/v1/admin/prompt_evals/#{record.id}/accept", headers: auth_headers_for(admin)
    expect(record.reload).to have_attributes(status: "accepted", accepted_by: admin)
    expect(AdminAuditLog.where(resource_type: "PromptEval").pluck(:action))
      .to contain_exactly("start_prompt_eval", "accept_prompt_eval")
  end

  it "explains why an eval can't start" do
    post "/v1/admin/prompt_evals", params: { prompt_name: "agent_orchestrator" }, headers: auth_headers_for(admin)
    expect(response).to have_http_status(:unprocessable_content)
  end

  it "is for Olli's admins only" do
    get "/v1/admin/prompt_evals", headers: auth_headers_for(create(:user))
    expect(response).to have_http_status(:forbidden)
  end
end
