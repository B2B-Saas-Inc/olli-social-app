# frozen_string_literal: true

require "rails_helper"

# An API key may read a workspace its user belongs to, update it only while its
# plan includes API access and its subscription is current, and never delete it.
# Signed-in users can manage a workspace whose subscription lapsed. List and
# create are covered in workspace_creation_spec.rb.
RSpec.describe "Workspace member routes", type: :request do
  let(:user) { create(:user) }
  let(:workspace) { create(:workspace, owner: user, name: "Acme") }
  let(:token) { ApiKey.generate_for(user, name: "MCP").fetch(:token) }
  let(:key_headers) { { "X-API-Key" => token } }
  let(:session_headers) { auth_headers_for(user) }
  let(:rename) { { workspace: { name: "Renamed" } } }
  let(:error) { response.parsed_body["error"] }

  def subscribe(workspace, slug, **attributes)
    plan = SubscriptionPlan.find_or_create_by!(slug: slug) do |p|
      p.name = slug.titleize
      p.price_per_user_cents = 2900
      p.active = true
      p.features = []
      p.limits = {}
    end
    WorkspaceSubscription.create!({ workspace: workspace, subscription_plan: plan, status: :active,
                                    user_count: 1, price_per_user_cents: 2900 }.merge(attributes))
  end

  def read_workspace(headers, identifier = workspace.id)
    get "/v1/workspaces/#{identifier}", headers: headers
  end

  def update_workspace(headers, identifier = workspace.id, method: :patch)
    public_send(method, "/v1/workspaces/#{identifier}", params: rename, headers: headers, as: :json)
  end

  def delete_workspace(headers, identifier = workspace.id)
    delete "/v1/workspaces/#{identifier}", headers: headers
  end

  # Every state a workspace can be in, and what an API key's update gets there.
  states = {
    "with no subscription record" => { setup: ->(_) {}, update: "plan_limit" },
    "on the free plan" => { setup: ->(w) { subscribe(w, "free") }, update: "plan_limit" },
    "on a current Team plan" => { setup: ->(w) { subscribe(w, "team") }, update: :ok },
    "on a canceled Team plan" => {
      setup: ->(w) { subscribe(w, "team", status: :canceled) }, update: "subscription_required"
    },
    "on a canceled Team plan under a manual override" => {
      setup: ->(w) { subscribe(w, "team", status: :canceled, manual_override: true) }, update: :ok
    }
  }

  states.each do |state, expected|
    context "with a workspace #{state}" do
      before { instance_exec(workspace, &expected[:setup]) }

      %i[id slug].each do |lookup|
        context "when addressed by #{lookup}" do
          let(:identifier) { workspace.public_send(lookup) }

          it "lets an API key read it" do
            read_workspace(key_headers, identifier)

            expect(response).to have_http_status(:ok)
            expect(response.parsed_body.dig("data", "id")).to eq(workspace.id)
          end

          if expected[:update] == :ok
            it "lets an API key update it" do
              update_workspace(key_headers, identifier)

              expect(response).to have_http_status(:ok)
              expect(workspace.reload.name).to eq("Renamed")
            end
          else
            it "refuses an API key's update with 402 and changes nothing" do
              update_workspace(key_headers, identifier)

              expect(response).to have_http_status(:payment_required)
              expect(response.body).to include(expected[:update])
              expect(workspace.reload.name).to eq("Acme")
            end
          end

          it "refuses an API key's delete" do
            delete_workspace(key_headers, identifier)

            expect(response).to have_http_status(:forbidden)
            expect(error["code"]).to eq("API_KEY_NOT_ALLOWED")
            expect(Workspace.exists?(workspace.id)).to be(true)
          end

          it "lets a signed-in admin read it" do
            read_workspace(session_headers, identifier)

            expect(response).to have_http_status(:ok)
            expect(response.parsed_body.dig("data", "id")).to eq(workspace.id)
          end

          it "lets a signed-in admin update it" do
            update_workspace(session_headers, identifier)

            expect(response).to have_http_status(:ok)
            expect(workspace.reload.name).to eq("Renamed")
          end

          it "lets the signed-in owner delete it" do
            delete_workspace(session_headers, identifier)

            expect(response).to have_http_status(:ok)
            expect(Workspace.exists?(workspace.id)).to be(false)
          end
        end
      end
    end
  end

  describe "PUT, which the web app also sends" do
    it "refuses an API key on a free workspace" do
      update_workspace(key_headers, method: :put)

      expect(response).to have_http_status(:payment_required)
      expect(workspace.reload.name).to eq("Acme")
    end

    it "accepts a signed-in admin" do
      update_workspace(session_headers, method: :put)

      expect(response).to have_http_status(:ok)
    end
  end

  describe "an API key sent as a bearer token" do
    let(:bearer_headers) { { "Authorization" => "Bearer #{token}" } }

    it "reads a free workspace" do
      read_workspace(bearer_headers)

      expect(response).to have_http_status(:ok)
    end

    it "cannot update a free workspace" do
      update_workspace(bearer_headers)

      expect(response).to have_http_status(:payment_required)
      expect(workspace.reload.name).to eq("Acme")
    end

    it "cannot delete a workspace" do
      delete_workspace(bearer_headers)

      expect(response).to have_http_status(:forbidden)
      expect(Workspace.exists?(workspace.id)).to be(true)
    end
  end

  describe "a member who is not an admin" do
    let(:workspace) { create(:workspace, name: "Acme") }

    before do
      subscribe(workspace, "team")
      create(:workspace_membership, user: user, workspace: workspace, role: :member, status: :active)
    end

    { "an API key" => :key_headers, "a session token" => :session_headers }.each do |caller, headers_name|
      it "can read with #{caller} but not update or delete" do
        headers = public_send(headers_name)

        read_workspace(headers)
        expect(response).to have_http_status(:ok)

        update_workspace(headers)
        expect(response).to have_http_status(:forbidden)

        delete_workspace(headers)
        expect(response).to have_http_status(:forbidden)

        expect(workspace.reload.name).to eq("Acme")
      end
    end
  end

  describe "someone outside the workspace" do
    let(:workspace) { create(:workspace, name: "Acme") }

    { "an API key" => :key_headers, "a session token" => :session_headers }.each do |caller, headers_name|
      %i[id slug].each do |lookup|
        it "finds nothing by #{lookup} with #{caller}" do
          headers = public_send(headers_name)
          identifier = workspace.public_send(lookup)

          read_workspace(headers, identifier)
          expect(response).to have_http_status(:not_found)

          update_workspace(headers, identifier)
          expect(response).to have_http_status(:not_found)

          delete_workspace(headers, identifier)
          expect(response).to have_http_status(:not_found)

          expect(workspace.reload.name).to eq("Acme")
        end
      end
    end
  end

  it "refuses a caller who is not signed in" do
    read_workspace({})
    expect(response).to have_http_status(:unauthorized)

    update_workspace({})
    expect(response).to have_http_status(:unauthorized)

    delete_workspace({})
    expect(response).to have_http_status(:unauthorized)
  end

  # A slug may look like a UUID, so someone could give their workspace the ID of
  # another one. The ID wins.
  describe "a slug that copies another workspace's ID" do
    let!(:imposter) do
      create(:workspace, slug: workspace.id).tap do |other|
        create(:workspace_membership, user: user, workspace: other, role: :admin, status: :active)
      end
    end

    it "does not take over that ID on the workspace routes" do
      update_workspace(session_headers)

      expect(workspace.reload.name).to eq("Renamed")
      expect(imposter.reload.name).not_to eq("Renamed")
    end

    it "does not take over that ID on routes inside the workspace" do
      campaign = create(:campaign, workspace: workspace)

      get "/v1/workspaces/#{workspace.id}/campaigns", headers: session_headers

      expect(response.parsed_body["data"].pluck("id")).to eq([campaign.id])
    end
  end

  # Only the :id in the path names a workspace here.
  it "ignores an id parameter on the list" do
    workspace

    get "/v1/workspaces", params: { id: "nothing" }, headers: key_headers

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body["data"].pluck("id")).to eq([workspace.id])
  end
end
