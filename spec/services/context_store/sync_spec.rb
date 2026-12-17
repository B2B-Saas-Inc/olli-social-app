# frozen_string_literal: true

require "rails_helper"

RSpec.describe ContextStore::Sync do
  let(:workspace) { create(:workspace) }
  let(:member) { member_of(workspace) }

  def live(ref) = workspace.context_entries.current.where(source_ref: ref)

  before do
    workspace.update_columns(settings: { "brand_voice" => "Plain and warm.", "brand_block_list" => %w[synergy leverage],
                                         "common_misspellings" => [{ "wrong" => "Ollie", "correct" => "Olli" }] })
    member.update_columns(ai_instructions: "Never use exclamation marks.")
  end

  it "mirrors each setting into one entry", :aggregate_failures do
    described_class.new(workspace).call
    expect(live("settings.brand_voice").sole).to have_attributes(kind: "voice", body: "Plain and warm.")
    expect(live("settings.brand_block_list").sole.body).to include("synergy, leverage")
    expect(live("settings.common_misspellings").sole.body).to include("Ollie → Olli")
    expect(live("user.ai_instructions").sole).to have_attributes(author: member, kind: "rule")
  end

  it "changes nothing when run again" do
    described_class.new(workspace).call
    expect { described_class.new(workspace).call }.not_to change(ContextEntry, :count)
  end

  it "supersedes a changed setting and retires a cleared one", :aggregate_failures do
    described_class.new(workspace).call
    workspace.update_columns(settings: { "brand_voice" => "Dry and exact." })
    described_class.new(workspace).call

    expect(live("settings.brand_voice").sole.body).to eq("Dry and exact.")
    expect(live("settings.brand_block_list")).to be_empty
  end

  it "retires the instructions of someone who left" do
    described_class.new(workspace).call
    WorkspaceMembership.find_by(user: member, workspace: workspace).update!(status: :inactive)
    described_class.new(workspace).call
    expect(live("user.ai_instructions")).to be_empty
  end
end
