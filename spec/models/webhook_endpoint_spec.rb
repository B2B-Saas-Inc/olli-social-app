# frozen_string_literal: true

require "rails_helper"

RSpec.describe WebhookEndpoint do
  let(:workspace) { create(:workspace) }

  def build_endpoint(**attributes)
    described_class.new({ workspace: workspace, url: "https://hooks.example.com/olli", events: %w[post.published] }.merge(attributes))
  end

  it "generates a secret on create and stores it encrypted", :aggregate_failures do
    endpoint = build_endpoint
    endpoint.save!

    expect(endpoint.secret).to start_with("whsec_")
    expect(endpoint.revealed_secret).to eq(endpoint.secret)
    stored = described_class.connection.select_value("SELECT encrypted_secret FROM webhook_endpoints WHERE id = '#{endpoint.id}'")
    expect(stored).to be_present
    expect(stored).not_to include(endpoint.secret)
    expect(described_class.find(endpoint.id).secret).to eq(endpoint.secret)
    expect(described_class.find(endpoint.id).revealed_secret).to be_nil
  end

  it "accepts only the known events, at least one" do
    expect(build_endpoint(events: %w[post.published post.failed])).to be_valid
    expect(build_endpoint(events: %w[post.created])).not_to be_valid
    expect(build_endpoint(events: [])).not_to be_valid
  end

  describe "url" do
    it "must be https" do
      expect(build_endpoint(url: "http://hooks.example.com/olli")).not_to be_valid
      expect(build_endpoint(url: "ftp://hooks.example.com")).not_to be_valid
      expect(build_endpoint(url: "not a url")).not_to be_valid
    end

    it "must not carry credentials" do
      expect(build_endpoint(url: "https://user:pass@hooks.example.com/")).not_to be_valid
    end

    context "when running in production" do
      before { allow(Rails.env).to receive(:local?).and_return(false) }

      %w[https://localhost/x https://127.0.0.1/x https://10.1.2.3/x https://192.168.1.1/x https://172.16.0.5/x
         https://169.254.169.254/x https://[::1]/x https://db.internal/x https://printer.local/x https://intranet/x].each do |url|
        it "refuses #{url}" do
          endpoint = build_endpoint(url: url)

          expect(endpoint).not_to be_valid
          expect(endpoint.errors[:url].join).to include("private or local")
        end
      end

      it "accepts a public host" do
        expect(build_endpoint(url: "https://hooks.example.com/olli")).to be_valid
        expect(build_endpoint(url: "https://93.184.216.34/olli")).to be_valid
      end
    end
  end

  it "limits a workspace to #{described_class::MAX_PER_WORKSPACE} endpoints" do
    described_class::MAX_PER_WORKSPACE.times { build_endpoint.save! }

    expect(build_endpoint).not_to be_valid
  end

  it "is removed with its workspace's data" do
    endpoint = build_endpoint.tap(&:save!)
    endpoint.deliveries.create!(event: "post.published", payload: {})

    expect { endpoint.destroy! }.to change(WebhookDelivery, :count).by(-1)
  end
end
