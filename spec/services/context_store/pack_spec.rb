# frozen_string_literal: true

require "rails_helper"

RSpec.describe ContextStore::Pack do
  let(:workspace) { create(:workspace) }
  let(:author) { workspace.owner }
  let(:other) { member_of(workspace) }
  let(:client) { instance_double(Ai::Jev::Client) }

  def note(kind, body, **attributes)
    ContextEntry.create!({ workspace: workspace, kind: kind, body: body, source_type: "user" }.merge(attributes))
  end

  before do
    note("rule", "Never use emojis.")
    note("voice", "Short sentences.", author: author)
    note("voice", "Long stories.", author: other)
    note("fact", "Our launch event is in March in Lisbon.")
    note("fact", "We were founded in 2019.")
  end

  def pack(**)
    described_class.new(workspace: workspace, author: author, brief: "Invite people to the Lisbon launch event",
                        client: client, **).call
  end

  context "without Jev" do
    before { allow(Ai::Jev).to receive(:enabled?).and_return(false) }

    it "keeps every rule and the author's voice, then facts that share words with the brief", :aggregate_failures do
      result = pack
      expect(result.ranked_by).to eq("words")
      expect(result.entries.map(&:body)).to eq(["Never use emojis.", "Short sentences.",
                                                "Our launch event is in March in Lisbon."])
      expect(result.text).to include("## Rules (always follow these)", "## Facts you may use")
    end
  end

  context "with Jev" do
    before { allow(Ai::Jev).to receive(:enabled?).and_return(true) }

    it "orders facts by Jev's usefulness score and drops the ones it finds useless" do
      answers = { "useful_0" => 0.2, "useful_1" => 1.8 }.to_h do |id, score|
        [id, Ai::Jev::Answer.new(id: id, type: "score", value: score, confidence: 0.9, probabilities: {})]
      end
      allow(client).to receive(:ask).and_return(Ai::Jev::Result.new(answers: answers, model: "jev", input_tokens: 10,
                                                                    cost_usd: 0))
      expect(pack.entries.map(&:body).last(1)).to eq(["Our launch event is in March in Lisbon."])
    end

    it "falls back to shared words when Jev is down" do
      allow(client).to receive(:ask).and_raise(Ai::Jev::Unavailable, "503")
      expect(pack.ranked_by).to eq("words")
    end
  end
end
