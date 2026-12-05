# frozen_string_literal: true

require "rails_helper"

RSpec.describe ComposePrompt, "defaults" do
  it "seeds reusable global prompts in every category without replacing existing content" do
    seed = Rails.root.join("db/seeds/compose_prompts.rb")
    load seed
    defaults = described_class.system_prompts.general.where(workspace_id: nil)
    expect(defaults.group(:category).count.keys).to match_array(ComposePrompt.categories.keys)
    defaults.each do |prompt|
      expect(prompt.variables).to match_array(prompt.body.scan(/\{\{(\w+)\}\}/).flatten.uniq)
    end
    prompt = defaults.first
    prompt.update!(body: "An administrator's edit")
    expect { load seed }.not_to(change { defaults.count })
    expect(prompt.reload.body).to eq("An administrator's edit")
  end
end
