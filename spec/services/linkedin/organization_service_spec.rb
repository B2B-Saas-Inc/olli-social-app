# frozen_string_literal: true

require "rails_helper"

RSpec.describe Linkedin::OrganizationService do
  let(:integration) { create(:integration) }
  let(:acls_url) { %r{\Ahttps://api\.linkedin\.com/rest/organizationAcls\?} }
  let(:batch_url) { %r{\Ahttps://api\.linkedin\.com/rest/organizations\?} }

  # The breaker is shared by the whole process; keep it out of these failures.
  before { allow(Rails.application.config.circuit_breakers[:linkedin]).to receive(:call).and_yield }

  def answer(body)
    { status: 200, body: body.to_json }
  end

  def stub_acls(*org_ids)
    elements = org_ids.map { |id| { organization: "urn:li:organization:#{id}" } }
    stub_request(:get, acls_url).to_return(answer(elements: elements))
  end

  def organization(id)
    { id: id, localizedName: "Page #{id}", vanityName: "page-#{id}" }
  end

  def page(id)
    a_hash_including(id: id.to_s, name: "Page #{id}", vanity_name: "page-#{id}")
  end

  # WebMock treats "(" and "%28" as the same, and LinkedIn does not, so these
  # read the request line as Net::HTTP is given it.
  def record_request_paths
    paths = []
    allow(Net::HTTP).to receive(:new).and_wrap_original do |build, *args|
      build.call(*args).tap do |http|
        allow(http).to receive(:request).and_wrap_original do |send_request, request, *rest, &block|
          paths << request.path
          send_request.call(request, *rest, &block)
        end
      end
    end
    paths
  end

  describe "#fetch_organizations" do
    let(:fetch) { described_class.new(integration).fetch_organizations }

    before { stub_acls(111, 222) }

    it "asks for every page in one batch request, with LinkedIn's list syntax unescaped" do
      stub_request(:get, batch_url).to_return(answer(results: {}))
      paths = record_request_paths

      fetch

      expect(paths.grep(%r{\A/rest/organizations[?/]})).to eq(["/rest/organizations?ids=List(111,222)"])
    end

    it "sends the same batch query again after refreshing a rejected token" do
      allow(Linkedin::OAuthService).to receive(:new)
        .and_return(instance_double(Linkedin::OAuthService, refresh_token: true))
      stub_request(:get, batch_url).to_return({ status: 401 }, answer(results: {}))
      paths = record_request_paths

      fetch

      expect(paths.grep(%r{\A/rest/organizations[?/]})).to eq(["/rest/organizations?ids=List(111,222)"] * 2)
    end

    it "returns the pages in the order the member's roles list them" do
      stub_request(:get, batch_url)
        .to_return(answer(results: { "222" => organization(222), "111" => organization(111) }))

      expect(fetch).to match([page(111), page(222)])
    end

    it "logs and leaves out a page LinkedIn refuses within the batch" do
      stub_request(:get, batch_url).to_return(
        answer(results: { "111" => organization(111) },
               statuses: { "111" => 200, "222" => 403 },
               errors: { "222" => { status: 403, message: "Viewer don't have permission" } })
      )
      allow(Rails.logger).to receive(:error)

      expect(fetch).to match([page(111)])
      expect(Rails.logger).to have_received(:error)
        .with("[OrganizationService] Error fetching org 222: 403 Viewer don't have permission")
    end

    it "looks the pages up one by one when LinkedIn refuses the batch" do
      stub_request(:get, batch_url).to_return(status: 400)
      [111, 222].each do |id|
        stub_request(:get, "https://api.linkedin.com/rest/organizations/#{id}").to_return(answer(organization(id)))
      end

      expect(fetch).to match([page(111), page(222)])
    end
  end
end
