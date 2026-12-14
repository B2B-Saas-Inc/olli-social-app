# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Link in bio pages", :bio_pages, :short_links do
  let(:workspace) { create(:workspace) }
  let(:page) { create(:bio_page, workspace: workspace, handle: "acme", display_name: "Acme <b>Co</b>", bio: "We make <things>.") }
  let!(:link) { create(:bio_item, bio_page: page, title: "Read our <blog>", url: "https://example.com/blog") }

  def visit(path, host: "olli.social", headers: {})
    host! host
    get path, headers: headers
  end

  it "serves the page as one document, with every value escaped", :aggregate_failures do
    BioPages::LinkSync.new(page).call
    visit "/acme"

    expect(response).to have_http_status(:ok)
    expect(response.media_type).to eq("text/html")
    html = response.body
    expect(html).to include("Acme &lt;b&gt;Co&lt;/b&gt;", "Read our &lt;blog&gt;")
    expect(html).not_to include("<b>Co</b>", "<blog>")
    expect(html).not_to match(/<script(?![^>]*ld\+json)/)
    expect(html).not_to match(%r{(src|href)="https?://(?!olli|ollisocial)}i)
    expect(response.headers["Content-Security-Policy"]).to include("default-src 'none'")
    expect(html).to include(%(rel="canonical"), "https://olli.social/acme")
  end

  it "points each link at its own short link on the page's host, with the visitor's source", :aggregate_failures do
    BioPages::LinkSync.new(page).call
    code = ShortLink.find_by!(bio_item: link).code

    visit "/acme?s=ig"

    expect(response.body).to include(%(href="/acme/#{code}?s=instagram"))
    expect(response.body).not_to include("example.com/blog")
  end

  it "counts each view without who the visitor is, and leaves robots out of the people", :aggregate_failures do
    BioPages::LinkSync.new(page).call
    visit "/acme", headers: { "User-Agent" => "Mozilla/5.0 (iPhone) Instagram 300", "Referer" => "https://l.instagram.com/" }
    visit "/acme", headers: { "User-Agent" => "Slackbot-LinkExpanding 1.0" }

    expect(BioPageView.count).to eq(2)
    person = BioPageView.find_by(bot: false)
    expect(person).to have_attributes(source: "instagram", in_app: "instagram", device: "mobile", referrer_host: "l.instagram.com")
    expect(person.attributes.keys).not_to include("ip_address", "user_agent")
    expect(person.visitor_hash).to match(/\A[0-9a-f]{16}\z/)
    expect(BioPageView.find_by(bot: true)).to be_present
  end

  it "sends a click through the short link, tags the destination with the source and counts it", :aggregate_failures do
    BioPages::LinkSync.new(page).call
    code = ShortLink.find_by!(bio_item: link).code

    visit "/acme/#{code}?s=tiktok", headers: { "User-Agent" => "Mozilla/5.0 (Linux; Android 14) Mobile" }

    expect(response).to have_http_status(:found)
    location = URI.parse(response.headers["Location"])
    expect(location.host).to eq("example.com")
    query = URI.decode_www_form(location.query).to_h
    expect(query["utm_source"]).to eq("tiktok")
    expect(query["utm_medium"]).to be_present
    click = ShortLinkClick.sole
    expect(click).to have_attributes(network: "bio", source: "tiktok", device: "mobile", bot: false)
    expect(click.visitor_hash).to be_present
  end

  it "ignores a source it does not know when a link is clicked" do
    BioPages::LinkSync.new(page).call
    code = ShortLink.find_by!(bio_item: link).code

    visit "/acme/#{code}?s=<script>"

    expect(response).to have_http_status(:found)
    expect(ShortLinkClick.sole.source).to be_nil
  end

  it "doesn't show a link that is switched off, or outside its schedule", :aggregate_failures do
    put_on_plan(workspace, "team")
    scheduled = create(:bio_item, bio_page: page, title: "Black Friday", url: "https://example.com/bf", starts_at: 2.days.from_now)
    expired = create(:bio_item, bio_page: page, title: "Old sale", url: "https://example.com/old", ends_at: 1.day.ago)
    off = create(:bio_item, bio_page: page, title: "Hidden one", url: "https://example.com/off", enabled: false)
    BioPages::LinkSync.new(page).call
    visit "/acme"

    expect(response.body).to include("Read our")
    expect(response.body).not_to include(scheduled.title, expired.title, off.title)
  end

  it "shows Olli's footer on a Free workspace only", :aggregate_failures do
    visit "/acme"
    expect(response.body).to include("Made with Olli Social")

    put_on_plan(workspace, "team")
    PublicBioPagesController.forget_all
    visit "/acme"
    expect(response.body).not_to include("Made with Olli Social")
    expect(response.body).to include("Report this page")
  end

  it "keeps a young Free page out of search results" do
    page.update!(published_at: 1.day.ago)
    visit "/acme"

    expect(response.body).to include(%(<meta name="robots" content="noindex">))
    expect(response.headers["X-Robots-Tag"]).to eq("noindex")
  end

  it "answers 404 for a draft, an unknown or badly formed handle, and never leaks a draft's links", :aggregate_failures do
    page.update!(status: "draft")
    visit "/acme"
    expect(response).to have_http_status(:not_found)

    visit "/nobody"
    expect(response).to have_http_status(:not_found)

    visit "/favicon.ico"
    expect(response).to have_http_status(:not_found)

    visit "/..%2f..%2fetc"
    expect(response).to have_http_status(:not_found)
  end

  it "answers 410 for a page Olli turned off, and for a suspended workspace", :aggregate_failures do
    page.disable!("phishing report")
    visit "/acme"
    expect(response).to have_http_status(:gone)
    expect(response.headers["X-Robots-Tag"]).to eq("noindex")

    page.enable!
    PublicBioPagesController.forget_all
    workspace.update!(suspended_at: Time.current)
    visit "/acme"
    expect(response).to have_http_status(:gone)
  end

  it "turns a link off when its page is turned off" do
    BioPages::LinkSync.new(page).call
    code = ShortLink.find_by!(bio_item: link).code
    page.disable!("abuse")
    ShortLinkRedirectsController.forget_all

    visit "/acme/#{code}"

    expect(response).to have_http_status(:gone)
    expect(ShortLinkClick.count).to eq(0)
  end

  it "sends an old handle to the new one for 30 days", :aggregate_failures do
    page.update!(handle: "acme-new")
    visit "/acme"

    expect(response).to have_http_status(:moved_permanently)
    expect(response.headers["Location"]).to eq("https://olli.social/acme-new")

    page.update_columns(handle_changed_at: 31.days.ago)
    PublicBioPagesController.forget_all
    visit "/acme"
    expect(response).to have_http_status(:not_found)
  end

  it "revalidates with an ETag" do
    visit "/acme"
    etag = response.headers["ETag"]

    visit "/acme", headers: { "If-None-Match" => etag }

    expect(response).to have_http_status(:not_modified)
  end

  it "only answers on the page domain, and keeps the app's API off it", :aggregate_failures do
    visit "/acme", host: "api.example.com"
    expect(response).to have_http_status(:not_found)

    visit "/v1/workspaces"
    expect(response).to have_http_status(:not_found)
  end

  it "redirects the page domain's home to Olli's site, and publishes a robots.txt", :aggregate_failures do
    visit "/"
    expect(response).to have_http_status(:found)

    visit "/robots.txt"
    expect(response.body).to include("User-agent")
  end

  it "serves pages on bio.ollisocial.com unless another domain is set", :aggregate_failures do
    ENV["BIO_PAGE_DOMAIN"] = nil
    expect(BioPages::Config.domain).to eq("bio.ollisocial.com")

    ENV["BIO_PAGE_DOMAIN"] = "https://Pages.Example.com/"
    expect(BioPages::Config.domain).to eq("pages.example.com")
  end

  it "does not answer on a host that is neither the page domain nor a workspace's own" do
    host! "elsewhere.example.com"
    get "/acme"

    expect(response).not_to have_http_status(:ok)
  end

  describe "reports" do
    it "takes a report from anyone, and shows the form first", :aggregate_failures do
      visit "/acme/report"
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Report this page")

      host! "olli.social"
      post "/acme/report", params: { reason: "scam", details: "Asks for money" }

      expect(response).to have_http_status(:ok)
      expect(BioPageReport.sole).to have_attributes(bio_page_id: page.id, reason: "scam", details: "Asks for money")
    end

    it "refuses a reason it does not know without an error" do
      host! "olli.social"
      post "/acme/report", params: { reason: "<script>" }

      expect(response).to have_http_status(:ok)
      expect(BioPageReport.count).to eq(0)
    end
  end

  describe "on a workspace's own domain" do
    let(:domain) { create(:short_link_domain, workspace: workspace, hostname: "bio.acme.com", status: :active, purpose: :bio_page) }

    before do
      put_on_plan(workspace, "team")
      page.update!(short_link_domain: domain)
      ShortLinks::Hosts.reset!
      BioPages::LinkSync.new(page).call
    end

    it "shows the page at the root and sends the old Olli address there", :aggregate_failures do
      visit "/", host: "bio.acme.com"
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Read our")
      expect(response.body).not_to include("Made with Olli Social")

      visit "/acme"
      expect(response).to have_http_status(:moved_permanently)
      expect(response.headers["Location"]).to eq("https://bio.acme.com/")
    end

    it "puts the links on the same domain, and they work", :aggregate_failures do
      code = ShortLink.find_by!(bio_item: link, host: "bio.acme.com").code
      visit "/", host: "bio.acme.com"
      expect(response.body).to include(%(href="/#{code}))

      visit "/#{code}?s=instagram", host: "bio.acme.com"
      expect(response).to have_http_status(:found)
      expect(ShortLinkClick.sole.source).to eq("instagram")
    end

    it "falls back to Olli's address when the plan no longer has a custom domain", :aggregate_failures do
      workspace.workspace_subscription.update!(subscription_plan: plan_for("free"))
      BioPages::Hosts.reset!
      PublicBioPagesController.forget_all
      visit "/acme"

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Made with Olli Social")
    end
  end

  describe "a link that stands out" do
    it "is marked with a star, heavier, and in a colour the others don't have", :aggregate_failures do
      link.update!(highlighted: true)
      BioPages::LinkSync.new(page).call
      visit "/acme"

      expect(response.body).to include('class="link solid hi"', '<b aria-hidden="true">&#9733; </b>')
      expect(response.body).to match(/\.link\.hi\{[^}]*box-shadow:var\(--hi-shadow\)/)
    end

    it "is plain when the link is not highlighted" do
      BioPages::LinkSync.new(page).call
      visit "/acme"

      expect(response.body).not_to include("&#9733;")
    end
  end

  describe "the company's brand, icons and button styles" do
    let(:png) { Rails.root.join("spec/fixtures/files/studio_post.png") }

    before { BioPages::LinkSync.new(page).call }

    def use_brand(palette: {}, fonts: {})
      BrandKit.new(workspace).update!(palette: { primary: "#0B3D91", accent: "#F59E0B", background: "#FFF8E7",
                                                 text: "#102030" }.merge(palette), fonts: fonts)
      page.update!(theme: page.theme.merge("preset" => "brand"))
    end

    it "draws the page in the brand kit's colours and fonts", :aggregate_failures do
      use_brand(fonts: { heading: "Playfair Display", body: "Lato" })
      visit "/acme"

      expect(response.body).to include("--bg:#FFF8E7", "--btn:#0B3D91", "--hi:#F59E0B", '--head:"Playfair Display",Georgia')
      expect(response.body).to include('--body:"Lato",system-ui')
    end

    it "serves an uploaded brand font from the page's own domain", :aggregate_failures do
      font = create(:brand_font, workspace: workspace, family: "Acme Sans", category: "serif")
      use_brand(fonts: { heading: "Acme Sans" })
      visit "/acme"

      expect(response.body).to include(
        %(@font-face{font-family:"Acme Sans";src:url(/_fonts/#{font.id}) format("truetype");font-weight:400;font-style:normal;),
        '--head:"Acme Sans",Georgia'
      )
      expect(response.headers["Content-Security-Policy"]).to include("font-src 'self'")

      visit "/_fonts/#{font.id}"
      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("font/ttf")
      expect(response.headers["Cache-Control"]).to include("immutable")
      expect(response.body.bytesize).to eq(Rails.root.join("spec/fixtures/files/brand_font.ttf").size)
    end

    it "serves a Google brand font from Olli's own copy, never from Google", :aggregate_failures do
      copy = GoogleFontFile.new(family: "Lora", weight: 700, style: "italic")
      copy.file.attach(io: Rails.root.join("spec/fixtures/files/brand_font.ttf").open, filename: "lora.ttf", content_type: "font/ttf")
      copy.save!
      use_brand(fonts: { body: "Lora" })
      visit "/acme"

      expect(response.body).to include(%(src:url(/_fonts/#{copy.id}) format("truetype");font-weight:700;font-style:italic), '--body:"Lora",Georgia')
      expect(response.body).not_to include("googleapis", "gstatic")
    end

    it "falls back to a system font, and fetches its copy, while a Google font isn't kept yet", :aggregate_failures do
      expect { use_brand(fonts: { heading: "Lora" }) }.to have_enqueued_job(BrandFonts::GoogleFilesJob).with("Lora")
      visit "/acme"

      expect(response.body).not_to include("@font-face")
      expect(response.body).to include('--head:"Lora",Georgia')
    end

    it "answers 404 for a font file that doesn't exist" do
      visit "/_fonts/#{SecureRandom.uuid}"

      expect(response).to have_http_status(:not_found)
    end

    it "follows the kit when the kit changes" do
      use_brand
      visit "/acme"
      BrandKit.new(workspace).update!(palette: { background: "#101820", text: "#F2F2F2" })
      page.reload
      BioPages::Renderer.new(page).call.html.then { |html| expect(html).to include("--bg:#101820") }
    end

    it "falls back to the default look while the kit is not set up", :aggregate_failures do
      page.update!(theme: page.theme.merge("preset" => "brand"))
      visit "/acme"

      expect(response.body).to include("--bg:#FFFFFF")
    end

    it "shows the company logo until the page has a picture, unless it is turned off", :aggregate_failures do
      workspace.logo_attachment.attach(io: png.open, filename: "logo.png", content_type: "image/png")
      visit "/acme"
      expect(response.body).to include('class="logo"')

      page.update!(theme: page.theme.merge("show_logo" => false))
      BioPages::Renderer.new(page.reload).call.html.then { |html| expect(html).not_to include('class="logo"') }
    end

    it "draws each profile as an icon with a name for screen readers", :aggregate_failures do
      create(:bio_item, bio_page: page, kind: "social", network: "instagram", title: "", url: "https://instagram.com/acme")
      BioPages::LinkSync.new(page).call
      visit "/acme"

      expect(response.body).to include('aria-label="Instagram"', "<svg ")
      expect(response.body).to include('class="socials outline"')
    end

    it "gives the brand style each network's own colour", :aggregate_failures do
      create(:bio_item, bio_page: page, kind: "social", network: "linkedin", title: "", url: "https://linkedin.com/company/acme")
      BioPages::LinkSync.new(page).call
      page.update!(theme: page.theme.merge("icon_style" => "brand"))
      visit "/acme"

      expect(response.body).to include('class="socials brand"', 'class="b-linkedin"', ".b-linkedin{background:#0A66C2")
    end

    it "draws the links in the chosen button style", :aggregate_failures do
      page.update!(theme: page.theme.merge("button_style" => "shadow"))
      visit "/acme"

      expect(response.body).to include('class="link shadow"', "--shadow:4px 4px 0")
    end

    it "uses the logo for the link preview when there is no picture" do
      workspace.logo_attachment.attach(io: png.open, filename: "logo.png", content_type: "image/png")
      visit "/acme"

      expect(response.body).to match(/og:image" content="[^"]+"/)
    end
  end
end
