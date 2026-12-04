# frozen_string_literal: true

require "rails_helper"

# Direct messages belong to one person, so a teammate's connection never serves
# them.
RSpec.describe "LinkedIn messaging connection", type: :request do
  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:base) { "/v1/workspaces/#{workspace.slug}/integrations/linkedin/messaging" }

  before do
    allow(UsageEnforcementService).to receive(:new)
      .and_return(instance_double(UsageEnforcementService, check_feature_access!: nil))
  end

  [[:get, ""], [:get, "/c1/messages"], [:post, "/c1/reply", { message: "Hello" }]].each do |method, suffix, params|
    describe "#{method.upcase} messaging#{suffix}" do
      %i[member admin].each do |role|
        it "asks a #{role} with no connection of their own to connect, even when a teammate has one" do
          caller = member_of(workspace, role: role)
          create(:integration, workspace: workspace, user: workspace.owner, access_token: "teammate")
          allow(Linkedin::MessagingService).to receive(:new)

          public_send(method, "#{base}#{suffix}", params: params, headers: auth_headers_for(caller))

          expect(response).to have_http_status(:not_found)
          expect(response.parsed_body.dig("error", "code")).to eq("integration_not_found")
          expect(response.parsed_body.dig("error", "message")).to include("your LinkedIn account")
          expect(Linkedin::MessagingService).not_to have_received(:new)
        end
      end
    end
  end

  it "reads conversations through the caller's own connection" do
    caller = member_of(workspace)
    create(:integration, workspace: workspace, user: workspace.owner, access_token: "teammate")
    own = create(:integration, workspace: workspace, user: caller, access_token: "own")
    service = instance_double(Linkedin::MessagingService, list_conversations: { conversations: [], paging: {} })
    allow(Linkedin::MessagingService).to receive(:new).with(integration: own).and_return(service)

    get base, headers: auth_headers_for(caller)

    expect(response).to have_http_status(:ok)
  end
end
