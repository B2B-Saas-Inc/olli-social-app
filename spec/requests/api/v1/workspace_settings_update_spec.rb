# frozen_string_literal: true

require "rails_helper"

# A settings update changes only the keys it names. The lists are replaced as a
# whole, and an empty string or empty array clears the one key it is sent for.
RSpec.describe "Workspace settings updates", type: :request do
  let(:user) { create(:user) }
  let(:stored) do
    {
      "ai_instructions" => "Write plainly.",
      "common_misspellings" => [{ "wrong" => "Oli", "correct" => "Olli" }],
      "brand_block_list" => ["synergy"],
      "brand_voice" => "Warm and direct."
    }
  end
  let(:workspace) { create(:workspace, owner: user, name: "Acme", settings: stored) }
  let(:headers) { auth_headers_for(user) }

  def update_workspace(attributes, method: :patch)
    public_send(method, "/v1/workspaces/#{workspace.id}",
                params: { workspace: attributes }, headers: headers, as: :json)
  end

  def expect_settings(expected)
    expect(response).to have_http_status(:ok)
    expect(workspace.reload.settings).to eq(expected)
    expect(response.parsed_body.dig("data", "attributes", "settings")).to eq(expected)
  end

  it "keeps the keys it does not name" do
    update_workspace({ settings: { ai_instructions: "Be brief." } })

    expect_settings(stored.merge("ai_instructions" => "Be brief."))
  end

  it "replaces a list it names as a whole" do
    update_workspace({ settings: { brand_block_list: ["leverage"] } })

    expect_settings(stored.merge("brand_block_list" => ["leverage"]))
  end

  it "keeps every setting when sent an empty settings object" do
    update_workspace({ name: "Renamed", settings: {} })

    expect_settings(stored)
    expect(workspace.name).to eq("Renamed")
  end

  it "saves brand_voice and keeps the other keys" do
    update_workspace({ settings: { brand_voice: "Dry and precise." } })

    expect_settings(stored.merge("brand_voice" => "Dry and precise."))
  end

  it "keeps every setting when sent only a key it does not permit" do
    update_workspace({ settings: { default_member_role: "admin" } })

    expect_settings(stored)
  end

  it "keeps every setting when sent null settings" do
    update_workspace({ name: "Renamed", settings: nil })

    expect_settings(stored)
  end

  it "leaves settings alone when the update does not mention them" do
    update_workspace({ name: "Renamed" })

    expect_settings(stored)
  end

  { ai_instructions: "", brand_voice: "", common_misspellings: [], brand_block_list: [] }.each do |key, empty|
    it "clears only #{key} when sent #{empty.inspect} for it" do
      update_workspace({ settings: { key => empty } })

      expect_settings(stored.merge(key.to_s => empty))
    end
  end

  # What the web app's Company settings tab sends on every save.
  it "applies all three keys sent together over PUT" do
    submitted = {
      ai_instructions: "",
      common_misspellings: [{ wrong: "ollie", correct: "Olli" }],
      brand_block_list: []
    }

    update_workspace({ settings: submitted }, method: :put)

    expect_settings(stored.merge(submitted.deep_stringify_keys))
  end

  it "stores the first settings of a workspace that has none" do
    workspace.update!(settings: {})

    update_workspace({ settings: { ai_instructions: "Be brief." } })

    expect_settings({ "ai_instructions" => "Be brief." })
  end

  it "merges over settings saved after the workspace was loaded" do
    loaded_earlier = Workspace.find(workspace.id)
    workspace.update!(settings: stored.merge("brand_block_list" => ["saved meanwhile"]))

    WorkspaceService.new(user).update_workspace(
      workspace: loaded_earlier, attributes: { settings: { "ai_instructions" => "Be brief." } }
    )

    expect(workspace.reload.settings)
      .to eq(stored.merge("ai_instructions" => "Be brief.", "brand_block_list" => ["saved meanwhile"]))
  end

  it "changes no setting when another attribute is invalid" do
    update_workspace({ name: "A", settings: { ai_instructions: "Be brief." } })

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body.dig("error", "details")).to include(a_string_matching(/Name/))
    expect(workspace.reload.settings).to eq(stored)
  end
end
