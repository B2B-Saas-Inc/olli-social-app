# frozen_string_literal: true

require "rails_helper"

# The profile holds a job title and personal AI instructions. The instructions go
# into AI prompts, so their length is limited, and only their author reads them.
RSpec.describe "Profile", type: :request do
  let(:user) { create(:user, job_title: "Founder", ai_instructions: "Write plainly.") }
  let(:headers) { auth_headers_for(user) }

  def update_profile(attributes, method: :put)
    public_send(method, "/v1/profile", params: { user: attributes }, headers: headers, as: :json)
  end

  def returned(attribute)
    response.parsed_body.dig("data", "attributes", attribute)
  end

  describe "updating" do
    %i[put patch].each do |method|
      it "saves the job title and AI instructions sent with #{method.upcase}" do
        update_profile({ job_title: "Head of Marketing", ai_instructions: "Be brief." }, method: method)

        expect(response).to have_http_status(:ok)
        expect(user.reload).to have_attributes(job_title: "Head of Marketing", ai_instructions: "Be brief.")
        expect(returned("job_title")).to eq("Head of Marketing")
        expect(returned("ai_instructions")).to eq("Be brief.")
      end
    end

    it "keeps the fields it does not name" do
      update_profile({ display_name: "Renamed" })

      expect(user.reload).to have_attributes(display_name: "Renamed", job_title: "Founder",
                                             ai_instructions: "Write plainly.")
    end

    it "clears a field sent as an empty string" do
      update_profile({ job_title: "", ai_instructions: "" })

      expect(response).to have_http_status(:ok)
      expect(user.reload).to have_attributes(job_title: "", ai_instructions: "")
    end

    { ai_instructions: 5000, job_title: 100 }.each do |attribute, limit|
      it "saves #{attribute} of #{limit} characters" do
        update_profile({ attribute => "a" * limit })

        expect(response).to have_http_status(:ok)
        expect(user.reload.public_send(attribute)).to eq("a" * limit)
      end

      it "refuses #{attribute} over #{limit} characters, blank or not" do
        original = user.public_send(attribute)

        ["a", " "].each do |character|
          update_profile({ attribute => character * (limit + 1) })

          expect(response).to have_http_status(:unprocessable_content)
          expect(response.parsed_body.dig("error", "details").join).to include("maximum is #{limit} characters")
          expect(user.reload.public_send(attribute)).to eq(original)
        end
      end
    end
  end

  # The web app keeps the signed-in user from this response, and fills the
  # profile forms from it.
  describe "signing in" do
    it "returns the job title and AI instructions" do
      post "/v1/auth/sign_in", params: { user: { email: user.email, password: "password123!" } }, as: :json

      expect(response).to have_http_status(:ok)
      expect(returned("job_title")).to eq("Founder")
      expect(returned("ai_instructions")).to eq("Write plainly.")
    end
  end

  describe "what other people see" do
    let(:teammate) { create(:user) }
    let(:workspace) { create(:workspace, owner: user) }

    before { create(:workspace_membership, workspace: workspace, user: teammate) }

    it "leaves AI instructions out of a teammate's view of the person" do
      get "/v1/workspaces/#{workspace.id}", headers: auth_headers_for(teammate)

      expect(response).to have_http_status(:ok)
      owner = response.parsed_body["included"].find { |resource| resource["id"] == user.id }
      expect(owner["attributes"]).to include("job_title" => "Founder")
      expect(owner["attributes"]).not_to have_key("ai_instructions")
    end

    it "returns them to their author" do
      get "/v1/profile", headers: headers

      expect(returned("ai_instructions")).to eq("Write plainly.")
    end
  end
end
