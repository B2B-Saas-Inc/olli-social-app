# frozen_string_literal: true

module Ai
  # AvatarContextService — Assembles the full context package for an avatar run.
  #
  # Coordinates WorkspaceContextEnricher, user preferences, and brand voice
  # into a unified structure consumed by AvatarService when building the
  # RubyPi agent's state.user_data.
  #
  # Designed to be called once per request before building the agent,
  # so context is pre-computed and not rebuilt mid-conversation.
  #
  # Usage:
  #   context = Ai::AvatarContextService.new(user: current_user, workspace: current_workspace).build
  #   # => { workspace_context: "## Workspace\n...", user_preferences: { ... }, brand_voice: "..." }
  class AvatarContextService
    # @param user [User] the current authenticated user
    # @param workspace [Workspace] the active workspace
    def initialize(user:, workspace:)
      @user = user
      @workspace = workspace
    end

    # Returns a hash suitable for storage in ::RubyPi::Agent::State#user_data.
    # Each key maps to a distinct context dimension:
    #
    # - :workspace_context — Formatted text block for system prompt injection
    # - :user_preferences — Hash of user-specific AI settings
    # - :brand_voice — String with brand voice guidelines (empty if not configured)
    #
    # @return [Hash]
    def build
      {
        workspace_context: workspace_context,
        user_preferences: user_preferences,
        brand_voice: brand_voice
      }
    end

    private

    # Delegates to WorkspaceContextEnricher for the full formatted context block.
    # This includes workspace identity, user info, campaigns, ICPs, and activity.
    #
    # @return [String]
    def workspace_context
      Ai::WorkspaceContextEnricher.new(user: @user, workspace: @workspace).build_context
    rescue StandardError => e
      Rails.logger.error("[AvatarContextService] Failed to build workspace context: #{e.message}")
      ""
    end

    # Builds user-specific preferences from available user attributes.
    # Currently sources ai_instructions (free-text AI customization) and
    # job_title (for role-aware responses). Extend this method as new
    # preference columns are added to the users table.
    #
    # @return [Hash]
    def user_preferences
      {
        ai_instructions: @user.ai_instructions.presence,
        job_title: @user.job_title.presence,
        role: @user.role_in(@workspace)
      }.compact
    rescue StandardError => e
      Rails.logger.error("[AvatarContextService] Failed to build user preferences: #{e.message}")
      {}
    end

    # Extracts brand voice from workspace settings jsonb.
    # Returns an empty string if no brand voice is configured,
    # allowing callers to use a simple .present? check.
    #
    # @return [String]
    def brand_voice
      @workspace.settings&.dig("brand_voice").presence || ""
    rescue StandardError => e
      Rails.logger.error("[AvatarContextService] Failed to extract brand voice: #{e.message}")
      ""
    end
  end
end
