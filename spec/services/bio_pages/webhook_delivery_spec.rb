# frozen_string_literal: true

require "rails_helper"

RSpec.describe BioPages::WebhookDelivery do
  let(:hosts) { {} }

  # Names the specs use resolve to the address given; any other lookup is real.
  def resolves(host, to)
    hosts[host] = to
    allow(Addrinfo).to receive(:getaddrinfo).and_wrap_original do |original, name, *rest|
      hosts.key?(name) ? [Addrinfo.ip(hosts[name])] : original.call(name, *rest)
    end
  end

  describe ".refusal" do
    it "accepts a public https address" do
      resolves("hooks.example", "93.184.216.34")

      expect(described_class.refusal("https://hooks.example/in?x=1")).to be_nil
    end

    it "refuses what could reach inside the network or isn't https", :aggregate_failures do
      resolves("internal.example", "10.0.0.5")
      resolves("metadata.example", "169.254.169.254")
      resolves("hooks.example", "93.184.216.34")

      expect(described_class.refusal("http://hooks.example/in")).to include("https://")
      expect(described_class.refusal("https://user:pw@hooks.example/in")).to include("username")
      expect(described_class.refusal("https://hooks.example:8443/in")).to include("port")
      expect(described_class.refusal("https://internal.example/in")).to include("public")
      expect(described_class.refusal("https://metadata.example/latest")).to include("public")
      expect(described_class.refusal("not a url")).to be_present
      expect(described_class.refusal("https://hooks.example/#{"a" * 2_100}")).to include("too long")
    end

    it "says so when the name doesn't exist" do
      allow(Addrinfo).to receive(:getaddrinfo).and_raise(SocketError)

      expect(described_class.refusal("https://nowhere.example/in")).to include("couldn't find")
    end
  end

  describe "#call" do
    before { resolves("hooks.example", "93.184.216.34") }

    let(:delivery) { described_class.new("https://hooks.example/in", "whsec_abc") }
    let(:args) { { event: "bio_page.signup", id: "s1", data: { email: "a@b.co" }, page: { handle: "acme" } } }

    it "posts the sign-up, signed so the receiver can check it", :aggregate_failures do
      stub = stub_request(:post, "https://hooks.example/in").to_return(status: 204)

      expect(delivery.call(**args)).to eq(204)
      expect(stub).to have_been_requested
      expect(WebMock).to(have_requested(:post, "https://hooks.example/in").with do |request|
        timestamp = request.headers["X-Olli-Timestamp"]
        expected = OpenSSL::HMAC.hexdigest("SHA256", "whsec_abc", "#{timestamp}.#{request.body}")
        request.headers["X-Olli-Signature"] == "sha256=#{expected}" && JSON.parse(request.body).dig("data", "email") == "a@b.co"
      end)
    end

    it "fails with a reason when the receiver answers with an error or a redirect", :aggregate_failures do
      stub_request(:post, "https://hooks.example/in").to_return(status: 500)
      expect { delivery.call(**args) }.to raise_error(described_class::Failed, /500/)

      stub_request(:post, "https://hooks.example/in").to_return(status: 302, headers: { "Location" => "https://elsewhere.example" })
      expect { delivery.call(**args) }.to raise_error(described_class::Failed, /302/)
    end

    it "fails when the receiver can't be reached" do
      stub_request(:post, "https://hooks.example/in").to_timeout

      expect { delivery.call(**args) }.to raise_error(described_class::Failed, /Couldn't reach/)
    end

    it "does not send to an address that has since moved somewhere private" do
      resolves("hooks.example", "127.0.0.1")

      expect { delivery.call(**args) }.to raise_error(described_class::Failed, /not a public/)
    end
  end
end
