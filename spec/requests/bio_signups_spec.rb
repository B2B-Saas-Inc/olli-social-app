# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Link in bio sign-up form", :bio_pages, :short_links do
  let(:workspace) { create(:workspace) }
  let(:form) do
    { "enabled" => true, "heading" => "Join <us>", "message" => "Monthly news.", "button" => "Sign me up", "thanks" => "You're in!" }
  end
  let!(:page) { create(:bio_page, workspace: workspace, handle: "acme", display_name: "Acme", settings: { "form" => form }) }

  before do
    allow(Addrinfo).to receive(:getaddrinfo).and_call_original
    allow(Addrinfo).to receive(:getaddrinfo).with("hooks.example", 443, :INET, :STREAM).and_return([Addrinfo.ip("93.184.216.34")])
    PublicBioPagesController.forget_all
  end

  def submit(fields = nil, path: "/acme/subscribe", host: "olli.social", **rest)
    host! host
    post path, params: fields || rest
  end

  describe "on the page" do
    it "shows the form, in the owner's words and escaped, posting to the page's own address", :aggregate_failures do
      host! "olli.social"
      get "/acme"

      html = response.body
      expect(html).to include("Join &lt;us&gt;", "Monthly news.", "Sign me up", %(action="/acme/subscribe"))
      expect(html).to include(%(name="name"), %(type="email"), "required")
      expect(html).not_to include("Join <us>")
      expect(html).not_to match(/<script(?![^>]*ld\+json)/)
    end

    it "shows no form until the owner turns it on" do
      page.update!(settings: {})
      PublicBioPagesController.forget_all
      host! "olli.social"
      get "/acme"

      expect(response.body).not_to include("signup-email", "<form")
    end
  end

  describe "sending it" do
    it "saves the name and email, and thanks them in the owner's words", :aggregate_failures do
      expect { submit(name: "  Sam   Visitor ", email: " Sam@Example.COM ") }.to change { page.signups.count }.by(1)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("You&#39;re in!")
      expect(page.signups.last).to have_attributes(name: "Sam Visitor", email: "sam@example.com", workspace_id: workspace.id, webhook_status: nil)
      expect(response.headers["Content-Security-Policy"]).to include("default-src 'none'")
    end

    it "queues the webhook when the page has one", :aggregate_failures do
      page.update!(settings: { "form" => form.merge("webhook_url" => "https://hooks.example/in") })

      expect { submit(name: "Sam", email: "sam@example.com") }.to have_enqueued_job(BioPages::SignupWebhookJob)
      expect(page.signups.last.webhook_status).to eq("pending")
    end

    it "gives the same thanks to someone already on the list, without adding them again", :aggregate_failures do
      submit(name: "Sam", email: "sam@example.com")

      expect { submit(name: "Someone else", email: "SAM@example.com") }.not_to(change { page.signups.count })
      expect(response).to have_http_status(:ok)
      expect(page.signups.first.name).to eq("Sam")
    end

    it "says what to fix, and saves nothing, for a bad address or a missing name", :aggregate_failures do
      expect { submit(name: "Sam", email: "not-an-email") }.not_to change(BioSignup, :count)
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("Email")

      submit(name: " ", email: "sam@example.com")
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("Name")
      expect(BioSignup.count).to eq(0)
    end

    it "refuses an over-long name, and a name or email sent as a list", :aggregate_failures do
      submit(name: "x" * 200, email: "sam@example.com")
      expect(response).to have_http_status(:unprocessable_content)

      submit({ name: %w[a b], email: { "x" => "y" } })
      expect(response).to have_http_status(:unprocessable_content)
      expect(BioSignup.count).to eq(0)
    end

    it "quietly drops a submission that fills the hidden field", :aggregate_failures do
      expect { submit(name: "Bot", email: "bot@example.com", website: "https://spam.example") }.not_to change(BioSignup, :count)
      expect(response).to have_http_status(:ok)
    end

    it "says the list is full once a page has all it can keep", :aggregate_failures do
      stub_const("BioSignup::MAX_PER_PAGE", 1)
      submit(name: "One", email: "one@example.com")

      submit(name: "Two", email: "two@example.com")

      expect(response).to have_http_status(:service_unavailable)
      expect(page.signups.count).to eq(1)
    end

    it "does nothing for a page with the form off, an unpublished page, or a page that isn't there", :aggregate_failures do
      page.update!(settings: {})
      PublicBioPagesController.forget_all
      submit(name: "Sam", email: "sam@example.com")
      expect(response).to have_http_status(:not_found)

      page.update!(settings: { "form" => form }, status: "draft")
      PublicBioPagesController.forget_all
      submit(name: "Sam", email: "sam@example.com")
      expect(response).to have_http_status(:not_found)

      submit({ name: "Sam", email: "sam@example.com" }, path: "/nobody/subscribe")
      expect(response).to have_http_status(:not_found)
      expect(BioSignup.count).to eq(0)
    end
  end
end
