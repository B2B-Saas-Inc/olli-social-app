# frozen_string_literal: true

# Controller: SwaggerUiController
# Serves the Swagger UI single-page application and the OpenAPI spec file.
# Gated behind SWAGGER_UI_ENABLED env var for production safety.
#
# This controller does NOT use Devise authentication or Pundit authorization
# because the Swagger UI is a static documentation viewer. Access control
# is handled at the env-var level: if SWAGGER_UI_ENABLED is not "true",
# all routes return 404.
class SwaggerUiController < ActionController::Base
  # Skip CSRF for API docs viewer
  skip_forgery_protection

  before_action :ensure_swagger_enabled!

  # GET /api-docs
  # Renders the Swagger UI HTML page that loads the OpenAPI spec.
  def index
    render html: swagger_ui_html.html_safe, layout: false
  end

  # GET /api-docs/openapi.yaml
  # Serves the OpenAPI specification file.
  def spec
    spec_path = Rails.root.join("docs", "openapi.yaml")

    if File.exist?(spec_path)
      send_file spec_path, type: "text/yaml", disposition: "inline"
    else
      render plain: "OpenAPI spec not found", status: :not_found
    end
  end

  private

  def ensure_swagger_enabled!
    unless ENV["SWAGGER_UI_ENABLED"] == "true"
      render plain: "Not Found", status: :not_found
    end
  end

  # Inline Swagger UI HTML using the unpkg CDN.
  # This avoids adding a gem dependency for the UI assets.
  def swagger_ui_html
    <<~HTML
      <!DOCTYPE html>
      <html lang="en">
      <head>
        <meta charset="UTF-8">
        <meta name="viewport" content="width=device-width, initial-scale=1.0">
        <title>Olli Social API Documentation</title>
        <link rel="stylesheet" href="https://unpkg.com/swagger-ui-dist@5/swagger-ui.css">
        <style>
          body { margin: 0; padding: 0; }
          .topbar { display: none; }
        </style>
      </head>
      <body>
        <div id="swagger-ui"></div>
        <script src="https://unpkg.com/swagger-ui-dist@5/swagger-ui-bundle.js"></script>
        <script>
          SwaggerUIBundle({
            url: '/api-docs/openapi.yaml',
            dom_id: '#swagger-ui',
            deepLinking: true,
            presets: [
              SwaggerUIBundle.presets.apis,
              SwaggerUIBundle.SwaggerUIStandalonePreset
            ],
            layout: "BaseLayout"
          });
        </script>
      </body>
      </html>
    HTML
  end
end
