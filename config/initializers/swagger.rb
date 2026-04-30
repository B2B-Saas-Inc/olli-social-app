# frozen_string_literal: true

# Swagger UI Configuration
#
# Swagger UI is gated behind SWAGGER_UI_ENABLED=true to prevent
# accidental exposure in production. When disabled, the /api-docs
# route returns 404.
#
# Enable in development:
#   SWAGGER_UI_ENABLED=true rails server
#
# Enable in production (NOT recommended for public-facing deploys):
#   fly secrets set SWAGGER_UI_ENABLED=true
#
# The OpenAPI spec is served from docs/openapi.yaml and does NOT
# include admin/superadmin endpoints or any secrets.
Rails.application.config.after_initialize do
  if ENV["SWAGGER_UI_ENABLED"] == "true"
    Rails.logger.info("[Swagger] Swagger UI enabled at /api-docs")
  else
    Rails.logger.info("[Swagger] Swagger UI disabled (set SWAGGER_UI_ENABLED=true to enable)")
  end
end
