# frozen_string_literal: true

module LinkedinHelpers
  LINKEDIN_TOKEN_URL = "https://www.linkedin.com/oauth/v2/accessToken"
  # LinkedIn's documented answer to an expired, revoked or invalid refresh token.
  DEAD_REFRESH_TOKEN_ANSWER = {
    error: "invalid_request",
    error_description: "The provided authorization grant or refresh token is invalid, expired or revoked"
  }.freeze

  def linkedin_connection(workspace, user: workspace.owner, **attributes)
    create(:integration, { workspace: workspace, user: user, platform: "linkedin",
                           access_token: "access-secret", refresh_token: "refresh-secret",
                           token_expires_at: 1.minute.ago, connected_at: 1.day.ago,
                           platform_settings: { "linkedin_user_id" => "member-#{user.id}" } }.merge(attributes))
  end

  def with_company_page(integration)
    integration.update!(platform_settings: integration.platform_settings.merge(
      "selected_organization_id" => "123", "selected_organization_name" => "Acme"
    ))
    Social::AccountSync.new(integration).linkedin_from_settings
    integration
  end

  def stub_linkedin_refresh(status: 400, body: DEAD_REFRESH_TOKEN_ANSWER)
    stub_request(:post, LINKEDIN_TOKEN_URL)
      .to_return(status: status, body: body.is_a?(String) ? body : body.to_json)
  end

  def stub_linkedin_env
    stub_const("ENV", ENV.to_h.merge(
                        "FRONTEND_URL" => "https://app.test",
                        "LINKEDIN_CLIENT_ID" => "client-id", "LINKEDIN_CLIENT_SECRET" => "client-secret",
                        "LINKEDIN_REDIRECT_URI" => "https://api.test/v1/integrations/linkedin/callback"
                      ))
  end

  # The real breaker is shared by the whole process, so refusals here would
  # open it for later examples.
  def fresh_linkedin_breaker
    breakers = Rails.application.config.circuit_breakers
    allow(Rails.application.config).to receive(:circuit_breakers)
      .and_return(breakers.merge(linkedin: CircuitBreaker.new(service: "test", threshold: 100, cooldown: 1)))
  end
end

RSpec.configure do |config|
  config.include LinkedinHelpers
end
