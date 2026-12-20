# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Studio templates started without a screenshot" do
  include_context "with every module on"
  include ActiveJob::TestHelper

  let(:workspace) { create(:workspace) }
  let(:admin) { workspace.owner }
  let(:member) { member_of(workspace) }
  let(:base) { "/v1/workspaces/#{workspace.slug}/studio/templates" }

  def attributes = response.parsed_body.dig("data", "attributes")
  def error_code = response.parsed_body.dig("error", "code")

  it "is refused on the Free plan" do
    post "#{base}/generate", params: { prompt: "A hiring card" }, headers: auth_headers_for(member), as: :json

    expect(response).to have_http_status(:forbidden)
    expect(workspace.studio_templates).to be_empty
  end

  context "with the Team plan" do
    before { put_on_plan(workspace, "team") }

    describe "designing from a description" do
      it "saves the description and queues the design", :aggregate_failures do
        expect do
          post "#{base}/generate", params: { prompt: "A bold hiring card", size: "4:5" }, headers: auth_headers_for(member), as: :json
        end.to have_enqueued_job(StudioDesignTemplateJob)

        expect(response).to have_http_status(:created)
        expect(attributes).to include("status" => "extracting", "origin" => "prompt", "prompt" => "A bold hiring card",
                                      "name" => "A bold hiring card")
        expect(workspace.studio_templates.sole.source_ref).to eq("size" => "4:5")
      end

      it "needs a description and a size it knows", :aggregate_failures do
        post "#{base}/generate", params: { prompt: " " }, headers: auth_headers_for(member), as: :json
        expect(error_code).to eq("PROMPT_REQUIRED")

        post "#{base}/generate", params: { prompt: "A card", size: "3:2" }, headers: auth_headers_for(member), as: :json
        expect(error_code).to eq("INVALID_SIZE")
        expect(workspace.studio_templates).to be_empty
      end

      it "is refused once the month's AI requests are used", :aggregate_failures do
        log_ai_requests(workspace, 5000)

        expect do
          post "#{base}/generate", params: { prompt: "A card" }, headers: auth_headers_for(member), as: :json
        end.not_to have_enqueued_job(StudioDesignTemplateJob)
        expect(response).to have_http_status(:too_many_requests)
        expect(error_code).to eq("AI_QUOTA_EXCEEDED")
      end

      it "tries a failed design again with one more AI request" do
        template = workspace.studio_templates.create!(name: "Card", created_by: member, origin: "prompt", prompt: "A card",
                                                      status: "failed", failure_reason: "No luck")

        expect { post "#{base}/#{template.id}/retry", headers: auth_headers_for(member) }
          .to have_enqueued_job(StudioDesignTemplateJob).with(template.id, member.id)
        expect(template.reload).to have_attributes(status: "extracting", failure_reason: nil)
      end
    end

    describe "a blank canvas" do
      it "is ready at once, with a headline to start from and no AI request", :aggregate_failures do
        post "#{base}/blank", params: { name: "Event card", size: "16:9" }, headers: auth_headers_for(member), as: :json

        expect(response).to have_http_status(:created)
        expect(attributes).to include("status" => "ready", "origin" => "blank", "name" => "Event card")
        expect(attributes.dig("definition", "canvas")).to include("width" => 1920, "height" => 1080)
        expect(attributes.dig("definition", "layers").pluck("field")).to eq(["headline"])
        expect(workspace.ai_usage_logs).to be_empty
      end
    end

    describe "a Figma frame" do
      let(:link) { "https://www.figma.com/design/AbCdEfGhIjKlMnOp/Social?node-id=12-345&t=x" }

      before do
        stub_const("ENV", ENV.to_h.merge("FIGMA_CLIENT_ID" => "id", "FIGMA_CLIENT_SECRET" => "secret",
                                         "FIGMA_REDIRECT_URI" => "https://api.test/v1/integrations/figma/callback"))
      end

      it "asks the person to connect Figma first" do
        post "#{base}/figma", params: { url: link }, headers: auth_headers_for(member), as: :json

        expect(response).to have_http_status(:unprocessable_content)
        expect(error_code).to eq("FIGMA_NOT_CONNECTED")
      end

      it "queues the import of the frame the link names", :aggregate_failures do
        workspace.figma_connections.create!(user: member, access_token: "t")

        expect { post "#{base}/figma", params: { url: link }, headers: auth_headers_for(member), as: :json }
          .to have_enqueued_job(StudioFigmaImportJob)
        expect(attributes).to include("status" => "extracting", "origin" => "figma")
        expect(workspace.studio_templates.sole.source_ref).to include("file_key" => "AbCdEfGhIjKlMnOp", "node_id" => "12:345")
      end

      it "refuses a link that names no frame" do
        workspace.figma_connections.create!(user: member, access_token: "t")

        post "#{base}/figma", params: { url: "https://www.figma.com/design/AbCdEfGhIjKlMnOp/Social" },
                              headers: auth_headers_for(member), as: :json

        expect(error_code).to eq("INVALID_FIGMA_LINK")
      end
    end

    describe "the template list" do
      it "leaves out the one-off designs agents made, unless asked for them", :aggregate_failures do
        definition = Studio::TemplateSchema.normalize(layers: [{ id: "headline", type: "text", text: "Hi" }])
        kept = workspace.studio_templates.create!(name: "Card", created_by: admin, status: "ready", definition: definition)
        one_off = workspace.studio_templates.create!(name: "Post image", created_by: admin, status: "ready",
                                                     definition: definition, origin: "agent")

        get base, headers: auth_headers_for(member)
        expect(response.parsed_body["data"].pluck("id")).to eq([kept.id])

        get base, params: { origin: "agent" }, headers: auth_headers_for(member)
        expect(response.parsed_body["data"].pluck("id")).to eq([one_off.id])
      end
    end

    describe "having the server draw the image" do
      let(:template) do
        definition = Studio::TemplateSchema.normalize(
          caption: { text: "Old caption" },
          layers: [
            { id: "panel", type: "shape", shape: "rect", x: 0, y: 0, width: 1080, height: 300, fill: "palette.primary" },
            { id: "headline", type: "text", x: 80, y: 400, width: 900, height: 300, text: "We raised", field: "headline" }
          ]
        )
        workspace.studio_templates.create!(name: "Launch", created_by: admin, status: "ready", definition: definition)
      end

      it "saves the design and its other shapes to the Library as one stack", :aggregate_failures do
        post "#{base}/#{template.id}/renders/draw", params: { values: { headline: "We shipped" } },
                                                    headers: auth_headers_for(member), as: :json

        expect(response).to have_http_status(:created)
        render = template.studio_renders.sole
        expect(render.values).to eq("headline" => "We shipped")
        expect(response.parsed_body.dig("data", "attributes", "asset_id")).to eq(render.asset_id)
        expect(render.asset.file.blob.content_type).to eq("image/jpeg")
        expect(workspace.assets.where(rendition_of_id: render.asset_id).count).to eq(3)
        expect(response.parsed_body.dig("meta", "draft_id")).to be_nil
      end

      it "opens a draft with the image when asked", :aggregate_failures do
        post "#{base}/#{template.id}/renders/draw", params: { caption: "We shipped it.", compose: true },
                                                    headers: auth_headers_for(member), as: :json

        draft = workspace.drafts.sole
        expect(response.parsed_body.dig("meta", "draft_id")).to eq(draft.id)
        expect(draft).to have_attributes(content: "We shipped it.", media_asset_id: template.studio_renders.sole.asset_id)
      end

      it "waits for a template that is still being made" do
        template.update!(status: "extracting")

        post "#{base}/#{template.id}/renders/draw", headers: auth_headers_for(member), as: :json

        expect(error_code).to eq("NOT_READY")
      end

      context "with a template bound to the feed" do
        let(:template) do
          definition = Studio::TemplateSchema.normalize(
            caption: { text: "Old caption" },
            layers: [
              { id: "headline", type: "text", x: 80, y: 400, width: 900, height: 300, text: "Headline", bind: "{{title}}" },
              { id: "byline", type: "text", x: 80, y: 760, width: 900, height: 80, text: "By Author", bind: "By {{author}}" },
              { id: "kicker", type: "text", x: 80, y: 300, width: 900, height: 60, text: "New on the blog", field: "kicker" }
            ]
          )
          workspace.studio_templates.create!(name: "Article", created_by: admin, status: "ready", definition: definition)
        end
        let(:feed) { workspace.rss_feeds.create!(url: "https://blog.example/feed", name: "The Blog", creator: admin) }
        let!(:item) do
          workspace.rss_feed_items.create!(rss_feed: feed, guid: "1", url: "https://blog.example/merger", title: "Merger approved",
                                           author: "Ada Jones", published_at: 2.days.ago)
        end

        it "fills the bound layers from the item, with given values on top", :aggregate_failures do
          post "#{base}/#{template.id}/renders/draw", params: { feed_item_id: item.id, values: { kicker: "Just in" } },
                                                      headers: auth_headers_for(member), as: :json

          expect(response).to have_http_status(:created)
          render = template.studio_renders.sole
          expect(render.values).to include("headline" => "Merger approved", "byline" => "By Ada Jones", "kicker" => "Just in")
          expect(render.rss_feed_item).to eq(item)
        end

        it "takes the newest item when asked for the latest, and drafts its title with its link", :aggregate_failures do
          workspace.rss_feed_items.create!(rss_feed: feed, guid: "0", url: "https://blog.example/old", title: "Older news",
                                           published_at: 9.days.ago)

          post "#{base}/#{template.id}/renders/draw", params: { feed_item_id: "latest", feed_id: feed.id, compose: true },
                                                      headers: auth_headers_for(member), as: :json

          expect(template.studio_renders.sole.rss_feed_item).to eq(item)
          expect(workspace.drafts.sole.content).to eq("Merger approved\n\nhttps://blog.example/merger")
        end

        it "says so when the item is not in this workspace", :aggregate_failures do
          post "#{base}/#{template.id}/renders/draw", params: { feed_item_id: SecureRandom.uuid },
                                                      headers: auth_headers_for(member), as: :json

          expect(response).to have_http_status(:unprocessable_content)
          expect(template.studio_renders).to be_empty
        end
      end
    end
  end
end
