# frozen_string_literal: true

require "rails_helper"

RSpec.describe ShortLinks::DomainCheck do
  let(:domain) { create(:short_link_domain, hostname: "go.brand.com") }
  let(:resolver) { instance_double(Resolv::DNS) }
  let(:fly) { instance_double(Fly::Certificates) }

  def txt(value)
    instance_double(Resolv::DNS::Resource::IN::TXT, strings: [value])
  end

  def cname(value)
    instance_double(Resolv::DNS::Resource::IN::CNAME, name: Resolv::DNS::Name.create("#{value}."))
  end

  def answer(txt: [], cname: [], addresses: {})
    allow(resolver).to receive(:getresources) do |name, type|
      if type == Resolv::DNS::Resource::IN::TXT then txt
      elsif type == Resolv::DNS::Resource::IN::CNAME then cname
      else
        Array(addresses.dig(name, type)).map { |ip| instance_double(type, address: ip) }
      end
    end
  end

  it "waits for both records and says which is missing" do
    answer(txt: [txt(domain.verification_token)])

    described_class.new(domain, resolver: resolver, fly: fly).call

    expect(domain.reload).to be_status_pending_dns
    expect(domain.last_error).to include("doesn't point at olli-social-api.fly.dev")
  end

  it "asks Fly for the certificate once DNS is right, and goes live when it is issued" do
    answer(txt: [txt(domain.verification_token)], cname: [cname("olli-social-api.fly.dev")])
    allow(fly).to receive(:add).with("go.brand.com").and_return("status" => "pending_validation")

    described_class.new(domain, resolver: resolver, fly: fly).call
    expect(domain.reload).to have_attributes(status: "pending_certificate", verified_at: be_present)

    allow(fly).to receive(:status).with("go.brand.com").and_return("status" => "active")
    described_class.new(domain, resolver: resolver, fly: fly).call
    expect(domain.reload).to have_attributes(status: "active", certificate_issued_at: be_present, last_error: nil)
  end

  it "accepts DNS that flattens the CNAME to the app's addresses" do
    a = Resolv::DNS::Resource::IN::A
    answer(txt: [txt(domain.verification_token)],
           addresses: { "go.brand.com" => { a => ["66.241.124.30"] }, "olli-social-api.fly.dev" => { a => ["66.241.124.30"] } })
    allow(fly).to receive(:add).and_return("status" => "active")

    described_class.new(domain, resolver: resolver, fly: fly).call

    expect(domain.reload).to be_status_active
  end

  it "says Olli has to finish when there's no Fly token" do
    answer(txt: [txt(domain.verification_token)], cname: [cname("olli-social-api.fly.dev")])
    allow(fly).to receive(:add).and_raise(Fly::Certificates::NotConfigured)

    described_class.new(domain, resolver: resolver, fly: fly).call

    expect(domain.reload).to have_attributes(status: "pending_certificate", last_error: described_class::WAITING_FOR_OLLI)
  end

  it "gives up on DNS after 48 hours" do
    domain.update_columns(created_at: 3.days.ago)
    answer

    described_class.new(domain, resolver: resolver, fly: fly).call

    expect(domain.reload).to be_status_failed
  end
end
