# frozen_string_literal: true

module TwitterHelpers
  TWITTER_TOKEN_URL = "https://api.x.com/2/oauth2/token"
  # X's answer to a used, expired or revoked refresh token, as developers report it.
  DEAD_REFRESH_TOKEN_ANSWER = {
    error: "invalid_request", error_description: "Value passed for the token was invalid."
  }.freeze

  def twitter_connection(workspace, user: workspace.owner, account_type: "personal", **attributes)
    integration = create(:integration, { workspace: workspace, user: user, platform: "twitter",
                                         access_token: "access-secret", refresh_token: "refresh-secret",
                                         token_expires_at: 1.minute.ago, connected_at: 1.day.ago,
                                         platform_settings: { "user_id" => "x-#{user.id}", "username" => "olli" } }
                                       .merge(attributes))
    create(:social_account, workspace: workspace, user: user, platform_name: "twitter", integration: integration,
                            account_type: account_type, external_id: "x-#{user.id}", handle: "olli", name: "Olli")
    integration
  end

  def stub_twitter_refresh(status: 400, body: DEAD_REFRESH_TOKEN_ANSWER)
    stub_request(:post, TWITTER_TOKEN_URL)
      .to_return(status: status, body: body.is_a?(String) ? body : body.to_json)
  end

  def stub_twitter_env
    stub_const("ENV", ENV.to_h.merge(
                        "FRONTEND_URL" => "https://app.test",
                        "TWITTER_CLIENT_ID" => "client-id", "TWITTER_CLIENT_SECRET" => "client-secret",
                        "TWITTER_REDIRECT_URI" => "https://api.test/v1/integrations/twitter/callback"
                      ))
  end
end

RSpec.configure do |config|
  config.include TwitterHelpers
end
