# frozen_string_literal: true

require "rails_helper"

# The avatar tools for the features added on 2026-12-08, each run on the Free
# plan and on the Team plan. They must refuse what the REST endpoints refuse,
# with the same message.
RSpec.describe Ai::AvatarToolRegistry, "#feature_tools" do
  include_context "with every module on"
  include ActiveJob::TestHelper

  let(:workspace) { create(:workspace) }
  let(:admin) { workspace.owner }
  let(:member) { member_of(workspace) }

  def run_tool(name, as: admin, **args)
    described_class.registry_for(user: as, workspace: workspace).find(name).call(args)
  end

  def published(platform, metrics, **attributes)
    column = platform == "linkedin" ? :linkedin_metrics : :post_metrics
    create(:calendar_event, workspace: workspace, user: admin, platform: platform, status: :published,
                            scheduled_for: 2.days.ago, column => metrics, **attributes)
  end

  def modules_off
    allow(FeatureFlagService).to receive(:evaluate).and_return({})
  end

  it "registers every new tool in the schema the MCP reads" do
    names = described_class.schema_definitions.map { |tool| tool.dig(:function, :name).to_s }

    expect(names).to include("get_post_metrics", "sync_x_post_metrics", "search_mentions", "create_mention",
                             "get_link_settings", "update_link_settings", "get_short_link_clicks",
                             "get_studio_templates", "get_studio_template", "create_studio_template",
                             "suggest_studio_copy", "design_studio_template", "create_blank_studio_template",
                             "import_figma_studio_template", "create_studio_image")
  end

  describe "post numbers" do
    before do
      published("linkedin", { "likes" => 3, "impressions" => 100, "synced_at" => "2026-12-07T10:00:00Z" })
      published("bluesky", { "likes" => 5, "comments" => 2, "synced_at" => "2026-12-07T10:00:00Z" })
      published("youtube", { "views" => 40, "likes" => 1 })
    end

    %w[free team].each do |plan|
      it "reads every network's numbers on the #{plan} plan" do
        put_on_plan(workspace, plan) if plan == "team"

        result = run_tool(:get_post_metrics, as: member)

        expect(result[:networks].pluck(:platform)).to contain_exactly("linkedin", "bluesky", "youtube")
        expect(result[:networks].find { |n| n[:platform] == "youtube" }).to include(impressions_or_views: 40, likes: 1)
        expect(result[:posts].size).to eq(3)
      end
    end

    it "filters to one network" do
      expect(run_tool(:get_post_metrics, platform: "bluesky")[:posts].pluck(:platform)).to eq(["bluesky"])
    end

    it "is closed while the analytics module is off, as GET analytics/posts is" do
      modules_off

      expect(run_tool(:get_post_metrics)).to include(success: false, code: "module_disabled")
    end

    it "sums get_analytics over every network, not LinkedIn alone" do
      expect(run_tool(:get_analytics)).to include(total_posts: 3, total_likes: 9, total_comments: 2,
                                                  total_impressions_or_views: 140)
    end

    it "refuses an X sync on the Free plan with the upgrade message" do
      expect(run_tool(:sync_x_post_metrics)).to include(success: false, error: Social::XAccess::MESSAGE,
                                                        upgrade_url: "/billing")
    end

    it "queues an X sync on the Team plan" do
      put_on_plan(workspace, "team")
      create(:integration, workspace: workspace, user: admin, platform: "twitter", access_token: "t")

      expect(run_tool(:sync_x_post_metrics)).to include(success: true, status: "queued")
      expect(PostMetricsSyncJob).to have_been_enqueued
    end
  end

  describe "mentions" do
    %w[free team].each do |plan|
      it "saves a LinkedIn company on the #{plan} plan and returns the token" do
        put_on_plan(workspace, plan) if plan == "team"

        result = run_tool(:create_mention, as: member, key: "linkedin", profile: "urn:li:organization:42", name: "Acme")

        profile = workspace.mention_profiles.sole
        expect(result).to include(success: true)
        expect(result[:mention]).to include(id: profile.id, token: "@[Acme](mention:#{profile.id})", networks: ["linkedin"])
      end
    end

    it "finds people tagged before" do
      profile = create(:mention_profile, workspace: workspace, name: "Ada Lovelace", last_used_at: 1.hour.ago)

      result = run_tool(:search_mentions, as: member, query: "ada")

      expect(result[:suggestions].pluck(:saved_id)).to include(profile.id)
    end

    it "says why a pasted profile cannot be tagged" do
      expect(run_tool(:create_mention, key: "linkedin", profile: "not a link", name: "X")).to include(success: false)
    end
  end

  describe "short links", :short_links do
    let!(:domain) { create(:short_link_domain, workspace: workspace, status: :active) }

    it "shows the settings and domains to members" do
      result = run_tool(:get_link_settings, as: member)

      expect(result).to include(shorten_by_default: true, branded_domains_allowed: false)
      expect(result[:domains].pluck(:hostname)).to eq([domain.hostname])
    end

    it "lets only admins change them" do
      expect(run_tool(:update_link_settings, as: member, shorten_by_default: false)).to include(success: false)
      expect(run_tool(:update_link_settings, shorten_by_default: false)).to include(success: true)
      expect(workspace.reload.settings.dig("short_links", "shorten_by_default")).to be(false)
    end

    it "changes UTM values with the endpoint's checks" do
      result = run_tool(:update_link_settings, utm: { utm_medium: { value: "social", override: true } })
      expect(result[:settings][:utm]["utm_medium"]).to eq("value" => "social", "override" => true)

      expect(run_tool(:update_link_settings, utm: { utm_secret: { value: "x" } })).to include(success: false)
    end

    it "refuses an own domain on the Free plan with the upgrade message" do
      result = run_tool(:update_link_settings, domain_id: domain.id)

      expect(result).to include(success: false, error: ShortLinks::DomainAccess::MESSAGE, upgrade_url: "/billing")
      expect(workspace.reload.settings.dig("short_links", "domain_id")).to be_nil
    end

    it "uses an own domain on the Team plan" do
      put_on_plan(workspace, "team")

      expect(run_tool(:update_link_settings, domain_id: domain.id)).to include(success: true)
      expect(run_tool(:get_link_settings)[:host]).to eq(domain.hostname)
    end

    %w[free team].each do |plan|
      it "counts clicks on the #{plan} plan, bots apart" do
        put_on_plan(workspace, plan) if plan == "team"
        event = published("linkedin", {})
        link = create(:short_link, workspace: workspace, calendar_event: event)
        2.times { ShortLinkClick.create!(short_link: link, workspace: workspace, clicked_at: 1.hour.ago, network: "linkedin", device: "mobile") }
        ShortLinkClick.create!(short_link: link, workspace: workspace, clicked_at: 1.hour.ago, network: "linkedin", bot: true)

        result = run_tool(:get_short_link_clicks, as: member)

        expect(result).to include(total_clicks: 2, bot_clicks: 1, by_device: { "mobile" => 2 })
        expect(result[:links].sole).to include(short_url: link.url, clicks: 2, bot_clicks: 1)
        expect(result[:links].sole[:post]).to include(calendar_event_id: event.id)
      end
    end

    it "says what since must look like" do
      expect(run_tool(:get_short_link_clicks, since: "last week")).to include(success: false)
    end
  end

  describe "Studio" do
    let(:png) { Rails.root.join("spec/fixtures/files/studio_post.png") }
    let(:image) do
      workspace.assets.create!(name: "Screenshot", asset_type: :image, uploaded_by_id: admin.id).tap do |asset|
        asset.file.attach(io: png.open, filename: "post.png", content_type: "image/png")
      end
    end
    let(:template) do
      definition = Studio::TemplateSchema.normalize(
        layers: [{ id: "headline", type: "text", x: 0, y: 0, width: 900, height: 200, text: "We raised", field: "headline" }]
      )
      workspace.studio_templates.create!(name: "Launch", created_by: admin, status: "ready", definition: definition)
    end

    it "refuses every Studio tool on the Free plan with the upgrade message" do
      { get_studio_templates: {}, get_studio_template: { template_id: template.id },
        create_studio_template: { asset_id: image.id },
        design_studio_template: { prompt: "A hiring card" }, create_blank_studio_template: {},
        import_figma_studio_template: { url: "https://www.figma.com/design/AbCdEfGhIjKlMnOp/x?node-id=1-2" },
        create_studio_image: { template_id: template.id },
        suggest_studio_copy: { template_id: template.id, topic: "Hiring" } }.each do |name, args|
        expect(run_tool(name, **args)).to include(success: false, code: "feature_not_available", feature: "studio",
                                                  upgrade_url: "/billing")
      end
      expect(StudioExtractTemplateJob).not_to have_been_enqueued
      expect(StudioDesignTemplateJob).not_to have_been_enqueued
      expect(workspace.studio_templates.where.not(id: template.id)).to be_empty
    end

    context "with the Team plan" do
      before { put_on_plan(workspace, "team") }

      it "is closed while the studio module is off" do
        modules_off

        expect(run_tool(:get_studio_templates)).to include(success: false, code: "module_disabled")
      end

      it "lists templates and reads one's fields" do
        template

        expect(run_tool(:get_studio_templates, as: member)[:templates].pluck(:id)).to eq([template.id])
        expect(run_tool(:get_studio_template, as: member, template_id: template.id)[:fields])
          .to contain_exactly(include("key" => "headline", "kind" => "text"))
      end

      it "makes a template from a Library image" do
        result = run_tool(:create_studio_template, as: member, asset_id: image.id, name: "From chat")

        created = workspace.studio_templates.sole
        expect(result).to include(success: true)
        expect(created).to have_attributes(name: "From chat", status: "extracting", created_by: member)
        expect(StudioExtractTemplateJob).to have_been_enqueued.with(created.id, member.id)
      end

      it "refuses a file that is not an image Studio reads" do
        doc = workspace.assets.create!(name: "Notes", asset_type: :document, uploaded_by_id: admin.id)
        doc.file.attach(io: StringIO.new("text"), filename: "notes.txt", content_type: "text/plain")

        expect(run_tool(:create_studio_template, asset_id: doc.id)).to include(success: false)
      end

      it "has Olli design a template from a description", :aggregate_failures do
        result = run_tool(:design_studio_template, as: member, prompt: "A bold hiring card", size: "9:16")

        created = workspace.studio_templates.sole
        expect(result).to include(success: true, template: include(id: created.id, status: "extracting", origin: "prompt"))
        expect(created).to have_attributes(prompt: "A bold hiring card", source_ref: { "size" => "9:16" }, created_by: member)
        expect(StudioDesignTemplateJob).to have_been_enqueued.with(created.id, member.id)
      end

      it "stops a design once the month's AI requests are used" do
        log_ai_requests(workspace, 5000)

        expect(run_tool(:design_studio_template, as: member, prompt: "A card")).to include(success: false, code: "AI_QUOTA_EXCEEDED")
        expect(workspace.studio_templates).to be_empty
      end

      it "starts a blank template to build by hand" do
        result = run_tool(:create_blank_studio_template, as: member, name: "Event card")

        expect(result).to include(success: true, template: include(name: "Event card", status: "ready", origin: "blank"))
      end

      it "asks for a Figma connection before importing a frame" do
        stub_const("ENV", ENV.to_h.merge("FIGMA_CLIENT_ID" => "id", "FIGMA_CLIENT_SECRET" => "s", "FIGMA_REDIRECT_URI" => "https://api.test/cb"))

        result = run_tool(:import_figma_studio_template, as: member, url: "https://www.figma.com/design/AbCdEfGhIjKlMnOp/x?node-id=1-2")

        expect(result).to include(success: false, code: "FIGMA_NOT_CONNECTED")
      end

      it "makes the finished image and saves it to the Library, with a draft when asked", :aggregate_failures do
        result = run_tool(:create_studio_image, as: member, template_id: template.id, values: { "headline" => "We hired" },
                                                caption: "We hired ten people.", compose: true)

        render = template.studio_renders.sole
        expect(result).to include(success: true, asset_id: render.asset_id, draft_id: workspace.drafts.sole.id)
        expect(render.values).to eq("headline" => "We hired")
        expect(workspace.drafts.sole).to have_attributes(user: member, media_asset_id: render.asset_id, content: "We hired ten people.")
      end

      it "fills the image from an RSS item, and says so when there is none", :aggregate_failures do
        bound = template.definition.deep_dup
        bound["layers"].find { |layer| layer["field"] == "headline" }["bind"] = "{{title}}"
        template.update!(definition: Studio::TemplateSchema.normalize(bound))

        expect(run_tool(:create_studio_image, as: member, template_id: template.id, feed_item_id: "latest"))
          .to include(success: false, error: "There is no feed item to fill from yet.")

        feed = workspace.rss_feeds.create!(url: "https://blog.example/feed", creator: workspace.owner)
        item = workspace.rss_feed_items.create!(rss_feed: feed, guid: "1", url: "https://blog.example/post", title: "Merger approved")
        result = run_tool(:create_studio_image, as: member, template_id: template.id, feed_item_id: item.id, compose: true)

        expect(result).to include(success: true, draft_id: workspace.drafts.sole.id)
        expect(template.studio_renders.sole).to have_attributes(rss_feed_item: item, values: include("headline" => "Merger approved"))
        expect(workspace.drafts.sole.content).to eq("Merger approved\n\nhttps://blog.example/post")
      end

      it "writes copy for the fields and hands over the editor" do
        service = instance_double(Ai::StudioTemplateService, suggest_copy: { "headline" => "We hired 10 people" })
        allow(Ai::StudioTemplateService).to receive(:new).and_return(service)

        result = run_tool(:suggest_studio_copy, as: member, template_id: template.id, topic: "Hiring")

        expect(result).to include(success: true, values: { "headline" => "We hired 10 people" },
                                  editor_path: "/studio/#{template.id}")
      end
    end
  end

  describe "Library sizes" do
    def sized(width, height, name)
      video_asset(workspace, admin).tap do |asset|
        asset.update!(name: name)
        asset.file.blob.update!(metadata: { "width" => width, "height" => height })
      end
    end

    it "lists main assets with their sizes and the networks each fits" do
      wide = sized(1920, 1080, "wide")
      square = sized(1080, 1080, "square")
      Assets::SizeGroup.new(wide).merge([square])

      assets = run_tool(:get_assets)[:assets]

      expect(assets.pluck(:id)).to eq([wide.id])
      sizes = assets.sole[:sizes].index_by { |size| size[:id] }
      expect(sizes[wide.id]).to include(main: true, width: 1920)
      expect(sizes[wide.id][:best_for]).to include("youtube", "twitter")
      expect(sizes[square.id][:best_for]).to include("linkedin", "facebook")
    end
  end
end
