# frozen_string_literal: true

require "rails_helper"

RSpec.describe Social::Signoff do
  let(:workspace) { create(:workspace) }

  it "ends a Free plan post with the line after a blank line" do
    expect(described_class.apply("Hello\n\n", workspace)).to eq("Hello\n\nPosted via Olli Social")
  end

  it "adds the line once, and alone to a post with no text" do
    expect(described_class.apply("Hello\n\nPosted via Olli Social", workspace)).to eq("Hello\n\nPosted via Olli Social")
    expect(described_class.apply("", workspace)).to eq("Posted via Olli Social")
  end

  it "leaves posts alone on the Team and Custom plans" do
    %w[team custom].each do |slug|
      paid = create(:workspace)
      put_on_plan(paid, slug)
      expect(described_class.apply("Hello", paid.reload)).to eq("Hello")
    end
  end

  describe "post rules" do
    let(:limit) { Social::PostRules::TEXT_LIMITS.fetch("bluesky") }

    it "refuses a Free plan post that only the line makes too long, and says why" do
      text = "a" * (limit - 5)

      expect(Social::PostRules.errors("bluesky", text, nil)).to be_empty
      expect(Social::PostRules.errors("bluesky", text, nil, workspace: workspace))
        .to eq([described_class.too_long_message("bluesky")])
    end

    it "does not blame the line for a post that is already too long" do
      problems = Social::PostRules.errors("bluesky", "a" * (limit + 1), nil, workspace: workspace)

      expect(problems.join).not_to include("Posted via Olli Social")
    end

    it "still asks for text when a Free plan post has none" do
      expect(Social::PostRules.errors("linkedin", "", nil, workspace: workspace)).to eq(["LinkedIn posts need some text."])
    end
  end

  describe "publishing" do
    let(:user) { member_of(workspace) }
    let(:account) { create(:social_account, workspace: workspace, user: user) }
    let(:event) do
      create(:calendar_event, workspace: workspace, user: user, social_account: account, content: "Launch day",
                              status: :publishing)
    end

    def sent_text
      text = nil
      allow_any_instance_of(Linkedin::PostService).to receive(:create_post) do |_service, **args| # rubocop:disable RSpec/AnyInstance
        text = args[:commentary]
        { "id" => "urn:li:share:1" }
      end
      Social::Publisher.new(event).call
      text
    end

    it "sends a Free plan post with the line" do
      expect(sent_text).to eq("Launch day\n\nPosted via Olli Social")
    end

    it "sends a Team plan post as written" do
      put_on_plan(workspace, "team")

      expect(sent_text).to eq("Launch day")
    end
  end
end
