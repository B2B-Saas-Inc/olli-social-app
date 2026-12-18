# frozen_string_literal: true

require "rails_helper"

RSpec.describe Agents::OfflineEval::Verdict do
  def arm(rank: 0.6, kept: 2, status: "succeeded", asked: false)
    { "status" => status, "kept" => kept, "best_rank" => kept.positive? ? rank : nil, "asked" => asked }
  end

  def row(base: arm, cand: arm, preference: 0.5)
    { "baseline" => base, "candidate" => cand, "preference" => preference }
  end

  def summary(rows) = described_class.new(rows).summary

  it "passes a version as good as the one in use", :aggregate_failures do
    result = summary(Array.new(5) { row(cand: arm(rank: 0.7), preference: 0.6) })
    expect(result).to include("passed" => true, "reasons" => [], "cases" => 5, "preference" => 0.6)
    expect(result["candidate"]).to include("mean_rank" => 0.7, "failed" => 0)
  end

  it "needs enough briefs, ignoring skipped ones" do
    rows = Array.new(4) { row } + [{ "skipped" => "Agents are off." }]
    expect(summary(rows)["reasons"]).to eq(["Only 4 past briefs could be replayed; at least 5 are needed."])
  end

  it "fails a version that fails more briefs, ranks lower or is preferred less", :aggregate_failures do
    rows = [row(cand: arm(kept: 0)), row(cand: arm(status: "failed", kept: 0)), row(cand: arm(rank: 0.4), preference: 0.2),
            row(cand: arm(rank: 0.4), preference: 0.2), row(cand: arm(rank: 0.4), preference: 0.2)]
    reasons = summary(rows)["reasons"]
    expect(reasons).to include("It failed 2 briefs; the version in use failed 0.")
    expect(reasons).to include("Its posts ranked 0.4 on average; the version in use ranked 0.6.")
    expect(reasons.last).to start_with("Authors would prefer its posts")
  end

  it "doesn't count asking the person for a detail as a failure" do
    rows = Array.new(5) { row(cand: arm(kept: 0, asked: true), preference: nil) }
    expect(summary(rows)).to include("passed" => true)
  end
end
