# frozen_string_literal: true

require "rails_helper"

RSpec.describe Agents::PostImages do
  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:author) { workspace.owner }
  let(:definition) do
    Studio::TemplateSchema.normalize(
      layers: [
        { id: "panel", type: "shape", shape: "rect", x: 0, y: 0, width: 1080, height: 300, fill: "palette.primary" },
        { id: "headline", type: "text", x: 80, y: 400, width: 900, height: 300, text: "Sample headline", field: "headline" }
      ]
    )
  end
  let(:template) { workspace.studio_templates.create!(name: "Card", created_by: author, status: "ready", definition: definition) }
  let(:drafts) do
    [workspace.drafts.create!(user: author, content: "Lisbon opens on Monday. Come and say hello.", platform: "linkedin",
                              approval_state: "waiting"),
     workspace.drafts.create!(user: author, content: "Lisbon opens Monday.", platform: "instagram", approval_state: "waiting")]
  end
  let(:rows) { drafts.map { |draft| { "draft_id" => draft.id, "author_id" => author.id, "platform" => draft.platform } } }

  before { put_on_plan(workspace, "team") }

  def brief(image)
    Agents::Brief.from(workspace: workspace, user: author,
                       params: { goal: "Our Lisbon office opens", platforms: %w[linkedin instagram], image: image })
  end

  def images(image) = described_class.new(workspace: workspace, user: author, brief: brief(image))

  it "does nothing for a brief that asks for no image" do
    expect(images(nil).call(rows)).to be_nil
    expect(drafts.map { |draft| draft.reload.media_asset_id }).to eq([nil, nil])
  end

  it "fills the template with copy for the post and puts the image on every draft of the author", :aggregate_failures do
    copy = instance_double(Ai::StudioTemplateService, suggest_copy: { "headline" => "Lisbon is open" })
    allow(Ai::StudioTemplateService).to receive(:new).and_return(copy)

    output = images({ mode: "template", template_id: template.id }).call(rows)

    render = template.studio_renders.sole
    expect(output).to eq("mode" => "template", "template_id" => template.id, "status" => "added")
    expect(rows.pluck("asset_id")).to eq([render.asset_id, render.asset_id])
    expect(drafts.map { |draft| draft.reload.media_items }).to all(eq([{ "asset_id" => render.asset_id, "alt_text" => "Lisbon is open" }]))
    expect(drafts.map(&:approval_state)).to all(eq("waiting"))
    expect(copy).to have_received(:suggest_copy).with(template: template, user: author,
                                                      topic: a_string_including("Our Lisbon office opens", "Come and say hello."))
  end

  it "has Olli design a one-off and keeps it out of the template list", :aggregate_failures do
    design = instance_double(Ai::StudioDesignService, design: { definition: definition, model: "gemini-test" })
    allow(Ai::StudioDesignService).to receive(:new).and_return(design)

    output = images({ mode: "freeform" }).call(rows)

    made = workspace.studio_templates.find_by!(origin: "agent")
    expect(output).to eq("mode" => "freeform", "status" => "added")
    expect(workspace.studio_templates.listed).not_to include(made)
    expect(drafts.first.reload.media_items).to eq([{ "asset_id" => made.studio_renders.sole.asset_id, "alt_text" => "Sample headline" }])
    expect(design).to have_received(:design).with(workspace: workspace, user: author, prompt: "Our Lisbon office opens",
                                                  post: "Lisbon opens on Monday. Come and say hello.")
  end

  it "leaves the drafts as text and says why when the allowance is used up", :aggregate_failures do
    design = instance_double(Ai::StudioDesignService)
    allow(design).to receive(:design).and_raise(Ai::BaseService::QuotaExceededError, "You have used all 5000 AI requests.")
    allow(Ai::StudioDesignService).to receive(:new).and_return(design)

    output = images({ mode: "freeform" }).call(rows)

    expect(output).to eq("mode" => "freeform", "status" => "failed", "error" => "You have used all 5000 AI requests.")
    expect(drafts.map { |draft| draft.reload.media_asset_id }).to eq([nil, nil])
  end

  it "is skipped where the plan has no Studio", :aggregate_failures do
    request = brief({ mode: "freeform" })
    WorkspaceSubscription.where(workspace_id: workspace.id).delete_all

    output = described_class.new(workspace: workspace.reload, user: author, brief: request).call(rows)

    expect(output).to include("status" => "skipped", "error" => a_string_including("upgrade"))
    expect(drafts.map { |draft| draft.reload.media_asset_id }).to eq([nil, nil])
  end
end
