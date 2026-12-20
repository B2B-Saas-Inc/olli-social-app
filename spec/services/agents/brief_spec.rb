# frozen_string_literal: true

require "rails_helper"

RSpec.describe Agents::Brief do
  let(:workspace) { create(:workspace) }
  let(:owner) { workspace.owner }

  def brief(**params)
    described_class.from(workspace: workspace, user: owner, params: { goal: "Our Lisbon office opens",
                                                                      platforms: ["linkedin"] }.merge(params))
  end

  it "writes as the person asking by default, and turns links and text into sources", :aggregate_failures do
    result = brief(sources: ["https://example.com/news", "We hired 12 people.", { url: "https://example.com/b" }])
    expect(result.authors).to eq([owner])
    expect(result.sources).to eq([{ "url" => "https://example.com/news" }, { "text" => "We hired 12 people." },
                                  { "url" => "https://example.com/b" }])
    expect(result.pairs).to eq([[owner, "linkedin"]])
  end

  it "refuses a brief with nothing to say, an unknown network or a stranger as author", :aggregate_failures do
    expect { brief(goal: " ") }.to raise_error(described_class::Invalid, /what the posts are about/)
    expect { brief(platforms: ["myspace"]) }.to raise_error(described_class::Invalid, /myspace/)
    expect { brief(author_ids: [create(:user).id]) }.to raise_error(described_class::Invalid, /members/)
  end

  it "refuses a campaign from another workspace" do
    other = create(:campaign, workspace: create(:workspace))
    expect { brief(campaign_id: other.id) }.to raise_error(described_class::Invalid, /campaign/)
  end

  describe "an image for the posts" do
    let(:template) do
      definition = Studio::TemplateSchema.normalize(layers: [{ id: "headline", type: "text", text: "Hi", field: "headline" }])
      workspace.studio_templates.create!(name: "Card", created_by: owner, status: "ready", definition: definition)
    end

    it "is none unless asked for", :aggregate_failures do
      expect(brief.image).to be_nil
      expect(brief(image: { mode: "none" }).to_h).not_to have_key("image")
    end

    it "carries a freeform design or a ready template through to the run's input", :aggregate_failures do
      expect(brief(image: { mode: "freeform", template_id: template.id }).to_h["image"]).to eq("mode" => "freeform")
      expect(brief(image: { mode: "template", template_id: template.id }).to_h["image"])
        .to eq("mode" => "template", "template_id" => template.id)
    end

    it "refuses a way of making it that it does not know, and a template that is not ready", :aggregate_failures do
      template.update!(status: "extracting")

      expect { brief(image: { mode: "photo" }) }.to raise_error(described_class::Invalid, /freeform or from a template/)
      expect { brief(image: { mode: "template", template_id: template.id }) }.to raise_error(described_class::Invalid, /ready Studio template/)
      expect { brief(image: { mode: "template" }) }.to raise_error(described_class::Invalid, /ready Studio template/)
    end
  end
end
