# frozen_string_literal: true

require "rails_helper"

RSpec.describe ShortLinks::Plan, :short_links do
  let(:workspace) { create(:workspace) }

  def plan(platform: "linkedin", **)
    described_class.new(workspace: workspace, platform: platform, **)
  end

  it "shortens public web links" do
    expect(plan.shorten?("https://example.com/pricing")).to be(true)
  end

  it "leaves links long when they can't or shouldn't be shortened", :aggregate_failures do
    expect(plan.reason("https://olli.link/abc1234")).to eq(:already_short)
    expect(plan.reason("http://localhost:3000/x")).to eq(:not_public)
    expect(plan.reason("http://192.168.1.10/admin")).to eq(:not_public)
    expect(plan.reason("http://[::1]/x")).to eq(:not_public)
    expect(plan.reason("https://intranet/x")).to eq(:not_public)
    expect(plan.reason("https://printer.local/x")).to eq(:not_public)
    expect(plan.reason("https://user:secret@example.com/x")).to eq(:not_public)
    expect(plan.reason("https://example.com/#{"a" * 2100}")).to eq(:too_long)
  end

  it "leaves a workspace's own domain alone" do
    create(:short_link_domain, workspace: create(:workspace), hostname: "go.brand.com", status: :active)

    expect(plan.reason("https://go.brand.com/abc1234")).to eq(:already_short)
  end

  it "leaves a link the post skips, or every link when the post turns shortening off", :aggregate_failures do
    expect(plan(link_settings: { "skip" => ["https://example.com/a"] }).reason("https://example.com/a")).to eq(:skipped)
    expect(plan(link_settings: { "shorten" => false }).reason("https://example.com/a")).to eq(:off)
  end

  it "follows the workspace default when the post doesn't say" do
    workspace.update!(settings: { "short_links" => { "shorten_by_default" => false } })

    expect(plan.active?).to be(false)
  end

  it "leaves Instagram's links long, since captions don't link" do
    expect(plan(platform: "instagram").active?).to be(false)
  end

  it "is off when Olli's short domain isn't set" do
    ENV["SHORT_LINK_DOMAIN"] = ""

    expect(plan.active?).to be(false)
  end

  it "counts a shortened link at the short link's length" do
    counted = plan.counted_text("See https://example.com/a/very/long/path/that/goes/on?and=on and http://localhost/x")

    expect(counted).to eq("See https://olli.link/xxxxxxx and http://localhost/x")
  end

  it "uses the workspace's own domain when its plan allows it" do
    put_on_plan(workspace, "team")
    domain = create(:short_link_domain, workspace: workspace, hostname: "go.brand.com", status: :active)
    workspace.update!(settings: { "short_links" => { "domain_id" => domain.id } })

    expect(plan.host).to eq("go.brand.com")
  end

  it "falls back to Olli's domain when the workspace leaves the Team plan" do
    domain = create(:short_link_domain, workspace: workspace, hostname: "go.brand.com", status: :active)
    workspace.update!(settings: { "short_links" => { "domain_id" => domain.id } })

    expect(plan.host).to eq("olli.link")
  end
end
