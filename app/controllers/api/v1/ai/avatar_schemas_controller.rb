# frozen_string_literal: true

# AvatarSchemasController — Exposes avatar tool schemas as JSON for consumption
# by olli-social-mcp. Provides a single source of truth for all avatar tool definitions.
# The MCP server imports these schemas at startup instead of maintaining its own copies.
#
# Authentication: Skips standard Devise user authentication and instead validates
# a shared secret passed via the X-MCP-Secret header. This allows the MCP server
# (which runs outside the Rails app) to fetch schemas without a user session.
#
# GET /api/v1/ai/avatar_schemas — returns all tool schemas in OpenAI function format

class Api::V1::Ai::AvatarSchemasController < ApplicationController
  # Skip Devise authentication — the MCP server authenticates via shared secret
  skip_before_action :authenticate_user!, only: [:index]

  # Use shared secret authentication for all actions in this controller
  before_action :authenticate_mcp_request!

  # GET /api/v1/ai/avatar_schemas
  #
  # Returns all 34 avatar tool schemas in OpenAI function-calling format,
  # along with the current schema version and generation timestamp.
  # The MCP server uses this to dynamically register avatar tools
  # without maintaining duplicate schema definitions.
  #
  # Response format:
  #   {
  #     "tools": [ { "type": "function", "function": { "name": "...", ... } }, ... ],
  #     "version": "1.0.0",
  #     "generated_at": "2025-01-01T00:00:00Z"
  #   }
  def index
    # schema_definitions builds tool objects with nil user/workspace context —
    # only schema metadata (name, description, parameters) is extracted.
    tools = AvatarToolRegistry.schema_definitions

    render json: {
      tools: tools,
      version: AvatarToolRegistry::SCHEMA_VERSION,
      generated_at: Time.current.iso8601
    }
  end

  private

  # Authenticate MCP server requests via shared secret header.
  #
  # The MCP server must include the X-MCP-Secret header with a value
  # matching the MCP_SHARED_SECRET environment variable on the Rails side.
  # If the secret is blank or missing, all requests are rejected.
  def authenticate_mcp_request!
    secret = request.headers["X-MCP-Secret"]
    expected = ENV.fetch("MCP_SHARED_SECRET", nil)

    # Reject if no shared secret is configured or if the provided secret doesn't match
    return unless expected.blank? || secret != expected

    render json: { error: "Unauthorized" }, status: :unauthorized
  end
end
