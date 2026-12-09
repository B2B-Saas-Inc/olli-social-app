# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Studio" do
  include_context "with every module on"
  include ActiveJob::TestHelper

  let(:workspace) { create(:workspace) }
  let(:admin) { workspace.owner }
  let(:member) { member_of(workspace) }
  let(:base) { "/v1/workspaces/#{workspace.slug}/studio" }
  let(:png) { Rack::Test::UploadedFile.new(Rails.root.join("spec/fixtures/files/studio_post.png"), "image/png") }
  let(:definition) do
    Studio::TemplateSchema.normalize(
      caption: { text: "Old caption" },
      layers: [
        { id: "photo", type: "image", x: 0, y: 0, width: 1080, height: 600, field: "photo" },
        { id: "headline", type: "text", x: 80, y: 700, width: 900, height: 200, text: "We raised", field: "headline" }
      ]
    )
  end

  def make_template(by: admin, **attributes)
    workspace.studio_templates.create!({ name: "Launch", created_by: by, status: "ready", definition: definition }
                                         .merge(attributes)).tap do |template|
      template.source_image.attach(io: Rails.root.join("spec/fixtures/files/studio_post.png").open,
                                   filename: "post.png", content_type: "image/png")
    end
  end

  def library_image
    workspace.assets.create!(name: "Photo", asset_type: :image, uploaded_by_id: admin.id).tap do |asset|
      asset.file.attach(io: Rails.root.join("spec/fixtures/files/studio_post.png").open, filename: "p.png",
                        content_type: "image/png")
    end
  end

  context "with the Free plan" do
    it "is refused with an upgrade link" do
      get "#{base}/templates", headers: auth_headers_for(member)

      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body).to include("code" => "feature_not_available", "upgrade_url" => "/billing")
    end
  end

  context "with the Team plan" do
    before { put_on_plan(workspace, "team") }

    it "is hidden while the studio flag is off" do
      allow(FeatureFlagService).to receive(:evaluate).and_return({})

      get "#{base}/templates", headers: auth_headers_for(member)

      expect(response).to have_http_status(:not_found)
      expect(response.parsed_body.dig("error", "code")).to eq("module_disabled")
    end

    describe "uploading a screenshot" do
      it "saves the image and queues the AI reading" do
        expect do
          post "#{base}/templates", params: { source_image: png, name: "Weekly stat" }, headers: auth_headers_for(member)
        end.to have_enqueued_job(StudioExtractTemplateJob)

        expect(response).to have_http_status(:created)
        attributes = response.parsed_body.dig("data", "attributes")
        expect(attributes).to include("name" => "Weekly stat", "status" => "extracting", "definition" => {})
        expect(workspace.studio_templates.sole.source_image).to be_attached
      end

      it "names the template after the file when no name is given" do
        post "#{base}/templates", params: { source_image: png }, headers: auth_headers_for(member)

        expect(response.parsed_body.dig("data", "attributes", "name")).to eq("studio post")
      end

      it "refuses a file that is not a picture, whatever it claims to be" do
        fake = Rack::Test::UploadedFile.new(StringIO.new("%PDF-1.4 not an image"), "image/png", original_filename: "x.png")

        post "#{base}/templates", params: { source_image: fake }, headers: auth_headers_for(member)

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.parsed_body.dig("error", "code")).to eq("INVALID_IMAGE")
        expect(workspace.studio_templates).to be_empty
      end

      it "refuses when the month's AI requests are used up, before saving anything" do
        log_ai_requests(workspace, 5000)

        post "#{base}/templates", params: { source_image: png }, headers: auth_headers_for(member)

        expect(response).to have_http_status(:too_many_requests)
        expect(response.parsed_body.dig("error", "code")).to eq("AI_QUOTA_EXCEEDED")
        expect(workspace.studio_templates).to be_empty
        expect(StudioExtractTemplateJob).not_to have_been_enqueued
      end
    end

    it "lists the workspace's templates without their layouts" do
      make_template
      other = create(:workspace)
      other.studio_templates.create!(name: "Not ours")

      get "#{base}/templates", headers: auth_headers_for(member)

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["data"].map { |t| t.dig("attributes", "name") }).to eq(["Launch"])
      expect(response.parsed_body["data"].first["attributes"]).not_to have_key("definition")
    end

    it "shows one template with its layout" do
      template = make_template

      get "#{base}/templates/#{template.id}", headers: auth_headers_for(member)

      expect(response.parsed_body.dig("data", "attributes", "definition", "layers").size).to eq(2)
    end

    it "serves the screenshot's bytes for the editor's canvas" do
      template = make_template

      get "#{base}/templates/#{template.id}/source", headers: auth_headers_for(member)

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("image/png")
      expect(response.body.b).to start_with("\x89PNG".b)
    end

    describe "editing" do
      it "cleans the layout the editor sends and saves a thumbnail" do
        template = make_template(by: member)
        edited = definition.deep_dup
        edited["layers"][1]["style"]["size"] = 9000
        thumb = Rack::Test::UploadedFile.new(Rails.root.join("spec/fixtures/files/studio_post.png"), "image/png")

        patch "#{base}/templates/#{template.id}",
              params: { name: "Renamed", definition: edited.to_json, use_brand_kit: "true", thumbnail: thumb },
              headers: auth_headers_for(member)

        expect(response).to have_http_status(:ok)
        template.reload
        expect(template).to have_attributes(name: "Renamed", use_brand_kit: true)
        expect(template.definition["layers"][1]["style"]["size"]).to eq(400)
        expect(template.thumbnail).to be_attached
      end

      it "refuses a layout with nothing to draw" do
        template = make_template(by: member)

        patch "#{base}/templates/#{template.id}", params: { definition: { layers: [] } }, headers: auth_headers_for(member),
                                                  as: :json

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.parsed_body.dig("error", "code")).to eq("INVALID_TEMPLATE")
      end

      it "lets only the maker or an admin change a template" do
        template = make_template(by: admin)

        patch "#{base}/templates/#{template.id}", params: { name: "Mine now" }, headers: auth_headers_for(member)
        expect(response).to have_http_status(:forbidden)

        delete "#{base}/templates/#{template.id}", headers: auth_headers_for(admin)
        expect(response).to have_http_status(:no_content)
      end

      it "copies a template for anyone to change" do
        template = make_template(by: admin)

        post "#{base}/templates/#{template.id}/duplicate", headers: auth_headers_for(member)

        expect(response).to have_http_status(:created)
        copy = workspace.studio_templates.find(response.parsed_body.dig("data", "id"))
        expect(copy).to have_attributes(name: "Launch copy", created_by: member, definition: template.definition)
        expect(copy.source_image).to be_attached
      end

      it "reads a failed screenshot again" do
        template = make_template(by: member, status: "failed", failure_reason: "Busy", definition: {})

        expect do
          post "#{base}/templates/#{template.id}/retry", headers: auth_headers_for(member)
        end.to have_enqueued_job(StudioExtractTemplateJob).with(template.id, member.id)
        expect(template.reload).to have_attributes(status: "extracting", failure_reason: nil)
      end
    end

    describe "writing copy with AI" do
      it "returns new text for the template's fields" do
        template = make_template
        service = instance_double(Ai::StudioTemplateService)
        allow(Ai::StudioTemplateService).to receive(:new).and_return(service)
        allow(service).to receive(:suggest_copy).and_return("headline" => "We hired 10 people")

        post "#{base}/templates/#{template.id}/suggest_copy", params: { topic: "Hiring" }, headers: auth_headers_for(member)

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body.dig("data", "values")).to eq("headline" => "We hired 10 people")
        expect(service).to have_received(:suggest_copy).with(template: template, topic: "Hiring", user: member)
      end

      it "needs a topic" do
        template = make_template

        post "#{base}/templates/#{template.id}/suggest_copy", params: { topic: " " }, headers: auth_headers_for(member)

        expect(response.parsed_body.dig("error", "code")).to eq("TOPIC_REQUIRED")
      end
    end

    describe "exporting" do
      it "keeps the image in the Library with the values it was made from" do
        template = make_template
        photo = library_image

        post "#{base}/templates/#{template.id}/renders",
             params: { file: png, values: { headline: "New line", photo: { asset_id: photo.id }, extra: "x" }.to_json },
             headers: auth_headers_for(member)

        expect(response).to have_http_status(:created)
        render = template.studio_renders.sole
        expect(render.values).to eq("headline" => "New line", "photo" => { "asset_id" => photo.id })
        expect(render.asset).to have_attributes(asset_type: "image", tags: ["studio"], uploaded_by_id: member.id,
                                                file_format: "image/png")
        expect(template.reload).to have_attributes(renders_count: 1)
        expect(response.parsed_body.dig("meta", "draft_id")).to be_nil
      end

      it "opens the image in Compose as a draft with the post text" do
        template = make_template

        post "#{base}/templates/#{template.id}/renders",
             params: { file: png, values: "{}", caption: "Launch day!", compose: "true" }, headers: auth_headers_for(member)

        draft = workspace.drafts.find(response.parsed_body.dig("meta", "draft_id"))
        expect(draft).to have_attributes(content: "Launch day!", user: member,
                                         media_asset: template.studio_renders.sole.asset)
      end

      it "asks for the post text before opening Compose" do
        template = make_template

        post "#{base}/templates/#{template.id}/renders",
             params: { file: png, compose: "true" }, headers: auth_headers_for(member)

        expect(response.parsed_body.dig("error", "code")).to eq("CAPTION_REQUIRED")
        expect(workspace.assets).to be_empty
      end

      it "refuses an image from another workspace" do
        template = make_template
        foreign = create(:workspace).assets.create!(name: "x", asset_type: :image)

        post "#{base}/templates/#{template.id}/renders",
             params: { file: png, values: { photo: { asset_id: foreign.id } }.to_json }, headers: auth_headers_for(member)

        expect(response).to have_http_status(:not_found)
        expect(workspace.assets).to be_empty
      end

      describe "a stack of every size" do
        let(:template) { make_template }
        let(:main) { template.studio_renders.sole.asset }

        before do
          files = [blank_png(1080, 1080), blank_png(1080, 1350), blank_png(1080, 1920), blank_png(1920, 1080)]
          post "#{base}/templates/#{template.id}/renders",
               params: { files: files, values: { headline: "New line" }.to_json, caption: "Launch day!", compose: "true" },
               headers: auth_headers_for(member)
        end

        it "keeps every size as one Library stack, the template's own size listed first" do
          expect(response).to have_http_status(:created)
          expect(main.rendition_of_id).to be_nil
          expect(main.group.map { |asset| asset.dimensions.values_at(:width, :height) })
            .to eq([[1080, 1080], [1080, 1350], [1080, 1920], [1920, 1080]])
          expect(main.sizes).to all(have_attributes(asset_type: "image", tags: ["studio"]))
          expect(workspace.assets.main.count).to eq(1)
        end

        it "names each size by its shape" do
          expect(main.group.map(&:name)).to all(match(/\ALaunch \d{4}-\d{2}-\d{2} \d{2}\.\d{2} · (1:1|4:5|9:16|16:9)\z/))
        end

        it "puts the stack in the Compose draft, so each network gets the size that fits it" do
          draft = workspace.drafts.find(response.parsed_body.dig("meta", "draft_id"))
          expect(draft.media_asset).to eq(main)
          expect(Assets::SizeChoice.pick("instagram", main).dimensions.values_at(:width, :height)).to eq([1080, 1350])
          expect(Assets::SizeChoice.pick("twitter", main).dimensions.values_at(:width, :height)).to eq([1920, 1080])
        end
      end

      describe "a stack of JPEGs, as the browser now draws it" do
        let(:template) { make_template }
        let(:main) { template.studio_renders.sole.asset }

        before do
          files = [blank_jpeg(1080, 1080), blank_jpeg(1080, 1350), blank_jpeg(1080, 1920), blank_jpeg(1920, 1080)]
          post "#{base}/templates/#{template.id}/renders", params: { files: files, values: "{}" },
                                                           headers: auth_headers_for(member)
        end

        it "keeps each size as a JPEG" do
          expect(response).to have_http_status(:created)
          expect(main.group.map { |asset| asset.file.blob.content_type }).to all(eq("image/jpeg"))
          expect(main.group.map { |asset| asset.file.filename.extension }).to all(eq("jpg"))
          expect(main.group.map(&:file_format)).to all(eq("image/jpeg"))
          expect(main.group.map { |asset| asset.dimensions.values_at(:width, :height) })
            .to eq([[1080, 1080], [1080, 1350], [1080, 1920], [1920, 1080]])
        end

        it "passes the publish checks of the networks that take only JPEG or small files" do
          %w[instagram bluesky threads facebook linkedin twitter].each do |platform|
            picked = Assets::SizeChoice.pick(platform, main)
            expect(Social::MediaRules.errors(platform, picked)).to be_empty, "#{platform}: #{picked.file.blob.content_type}"
          end
        end
      end

      it "keeps a file as the type its bytes show, not the type it was sent as" do
        template = make_template
        sent_as_jpeg = Rack::Test::UploadedFile.new(blank_png(1080, 1080).path, "image/jpeg", true, original_filename: "a.jpg")

        post "#{base}/templates/#{template.id}/renders", params: { file: sent_as_jpeg }, headers: auth_headers_for(member)

        expect(response).to have_http_status(:created)
        blob = template.studio_renders.sole.asset.file.blob
        expect([blob.content_type, blob.filename.extension]).to eq(%w[image/png png])
      end

      it "refuses a file that is neither a JPEG nor a PNG" do
        template = make_template
        gif = Rack::Test::UploadedFile.new(StringIO.new("GIF89a\x01\x00\x01\x00".b), "image/gif", original_filename: "a.gif")

        post "#{base}/templates/#{template.id}/renders", params: { file: gif }, headers: auth_headers_for(member)

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body.dig("error", "code")).to eq("INVALID_IMAGE")
        expect(workspace.assets).to be_empty
      end

      it "refuses a stack whose sizes are not the template's shapes, and keeps nothing" do
        template = make_template

        [[blank_png(1080, 1350), blank_png(1080, 1080)],
         [blank_png(1080, 1080), blank_png(1080, 1080)],
         [blank_png(1080, 1080), blank_png(1200, 628)]].each do |files|
          post "#{base}/templates/#{template.id}/renders", params: { files: files }, headers: auth_headers_for(member)

          expect(response).to have_http_status(:unprocessable_entity)
          expect(response.parsed_body.dig("error", "code")).to eq("INVALID_SIZE")
        end
        expect(workspace.assets).to be_empty
        expect(template.studio_renders).to be_empty
      end

      it "lists what was made from a template" do
        template = make_template
        post "#{base}/templates/#{template.id}/renders", params: { file: png }, headers: auth_headers_for(member)

        get "#{base}/templates/#{template.id}/renders", headers: auth_headers_for(member)

        expect(response.parsed_body["data"].size).to eq(1)
        expect(response.parsed_body["data"].first.dig("attributes", "image_url")).to be_present
      end
    end

    it "serves a Library image's bytes for the canvas" do
      photo = library_image

      get "#{base}/images/#{photo.id}", headers: auth_headers_for(member)

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("image/png")
    end

    describe "the brand kit" do
      it "starts from defaults" do
        get "#{base}/brand_kit", headers: auth_headers_for(member)

        expect(response.parsed_body["data"]).to include("configured" => false, "logo_asset_id" => nil)
      end

      it "cannot be changed by a member" do
        patch "#{base}/brand_kit", params: { brand_kit: { palette: { primary: "#ff0000" } } },
                                   headers: auth_headers_for(member), as: :json

        expect(response).to have_http_status(:forbidden)
      end

      it "is changed by an admin, keeping only valid colours and fonts" do
        logo = library_image

        patch "#{base}/brand_kit",
              params: { brand_kit: { palette: { primary: "#ff0000", accent: "nope" }, fonts: { heading: "Oswald" },
                                     logo_asset_id: logo.id } },
              headers: auth_headers_for(admin), as: :json

        expect(response).to have_http_status(:ok)
        kit = response.parsed_body["data"]
        expect(kit["palette"]).to include("primary" => "#FF0000", "accent" => "#F59E0B")
        expect(kit["fonts"]).to eq("heading" => "Oswald", "body" => "Inter")
        expect(kit).to include("logo_asset_id" => logo.id, "configured" => true)
      end
    end
  end

  it "lists studio among the plan features and module flags" do
    put_on_plan(workspace, "team")

    get "/v1/workspaces/#{workspace.slug}/plan_features", headers: auth_headers_for(member)

    expect(response.parsed_body.dig("data", "features", "studio")).to be(true)
    expect(response.parsed_body.dig("data", "flags", "studio")).to be(true)
  end
end
