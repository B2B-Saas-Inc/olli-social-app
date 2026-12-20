# frozen_string_literal: true

require "rails_helper"

RSpec.describe StudioDesignTemplateJob do
  let(:workspace) { create(:workspace) }
  let(:user) { workspace.owner }
  let(:template) do
    workspace.studio_templates.create!(name: "Hiring", created_by: user, origin: "prompt", prompt: "A hiring card",
                                       source_ref: { "size" => "9:16" })
  end
  let(:service) { instance_double(Ai::StudioDesignService) }
  let(:definition) do
    Studio::TemplateSchema.normalize(canvas: { width: 1080, height: 1920 },
                                     layers: [{ id: "headline", type: "text", text: "Hiring", field: "headline" }])
  end

  before do
    allow(Ai::StudioDesignService).to receive(:new).and_return(service)
    allow(Studio::TemplateBuild).to receive(:add_thumbnail)
  end

  it "saves the design and marks the template ready", :aggregate_failures do
    allow(service).to receive(:design).and_return(definition: definition, model: "gemini-test")

    described_class.perform_now(template.id, user.id)

    expect(template.reload).to have_attributes(status: "ready", ai_model: "gemini-test", failure_reason: nil)
    expect(template.definition["canvas"]).to include("height" => 1920)
    expect(service).to have_received(:design).with(workspace: workspace, user: user, prompt: "A hiring card", size: "9:16")
    expect(Studio::TemplateBuild).to have_received(:add_thumbnail).with(template)
  end

  it "leaves the template failed with the reason when the allowance is used up" do
    allow(service).to receive(:design).and_raise(Ai::BaseService::QuotaExceededError, "You have used all 100 AI requests.")

    described_class.perform_now(template.id, user.id)

    expect(template.reload).to have_attributes(status: "failed", failure_reason: "You have used all 100 AI requests.")
  end

  it "does nothing for a template that is not a description waiting to be designed" do
    allow(service).to receive(:design)
    template.update!(origin: "screenshot")

    described_class.perform_now(template.id, user.id)

    expect(service).not_to have_received(:design)
  end
end
