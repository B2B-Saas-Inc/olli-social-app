# frozen_string_literal: true

require "rails_helper"

RSpec.describe StudioExtractTemplateJob do
  let(:workspace) { create(:workspace) }
  let(:user) { workspace.owner }
  let(:template) { workspace.studio_templates.create!(name: "Launch", created_by: user) }
  let(:service) { instance_double(Ai::StudioTemplateService) }
  let(:definition) { Studio::TemplateSchema.normalize(layers: [{ type: "text", text: "Hi", field: "headline" }]) }

  before { allow(Ai::StudioTemplateService).to receive(:new).and_return(service) }

  it "saves the template the AI read" do
    allow(service).to receive(:extract).and_return(definition: definition, source_box: [0, 0, 1, 1], model: "gemini-x")

    described_class.perform_now(template.id, user.id)

    expect(template.reload).to have_attributes(status: "ready", definition: definition, source_box: [0, 0, 1, 1],
                                               ai_model: "gemini-x", failure_reason: nil)
  end

  it "explains a reply that was not a template" do
    allow(service).to receive(:extract).and_raise(Studio::TemplateSchema::Invalid, "No layers could be read from the template.")

    described_class.perform_now(template.id, user.id)

    expect(template.reload).to have_attributes(status: "failed")
    expect(template.failure_reason).to include("No layers could be read")
  end

  it "fails without retrying when the provider is down, and reports it" do
    allow(service).to receive(:extract).and_raise(Ai::BaseService::ProviderError, "boom")
    allow(Rails.error).to receive(:report)

    described_class.perform_now(template.id, user.id)

    expect(template.reload.failure_reason).to eq(described_class::UNAVAILABLE)
    expect(Rails.error).to have_received(:report)
  end

  it "passes on the plan's message when the month's requests are used" do
    allow(service).to receive(:extract).and_raise(Ai::BaseService::QuotaExceededError, "You have used all 100 AI requests")

    described_class.perform_now(template.id, user.id)

    expect(template.reload.failure_reason).to eq("You have used all 100 AI requests")
  end

  it "leaves a template alone once it is no longer being read" do
    template.update!(status: "ready", definition: definition)
    allow(service).to receive(:extract)

    described_class.perform_now(template.id, user.id)

    expect(service).not_to have_received(:extract)
  end
end
