# frozen_string_literal: true

module Ai
  # Thin facade that delegates to individual tool classes in Ai::AvatarTools.
  #
  # Previously a 1,374-line god object (MEDIUM-2 audit finding), this class
  # is now a lightweight dispatcher. Each tool lives in its own file under
  # app/services/ai/avatar_tools/ and is auto-discovered by ToolRegistry.
  #
  # Usage:
  #   tools = Ai::AvatarTools::Facade.new(workspace: ws, user: u)
  #   tools.tool_definitions  # => Array of JSON schema Hashes
  #   tools.execute("get_campaigns", { "status" => "active" })
  class AvatarToolsFacade
    # @param workspace [Workspace] the current tenant
    # @param user [User] the authenticated actor
    def initialize(workspace:, user:)
      @workspace = workspace
      @user = user
    end

    # Collect JSON schema definitions from all registered tools.
    #
    # @return [Array<Hash>]
    def tool_definitions
      AvatarTools::ToolRegistry.definitions
    end

    # Dispatch a tool call by name, instantiating the matching tool class
    # with the current workspace/user context.
    #
    # @param tool_name [String] the machine name of the tool (e.g. "get_campaigns")
    # @param input [Hash] parameters from the AI function call
    # @return [Hash] result data from the tool, or an error hash
    def execute(tool_name, input)
      tool_class = AvatarTools::ToolRegistry.find(tool_name)
      tool_class.new(workspace: @workspace, user: @user).call(input)
    rescue AvatarTools::ToolRegistry::UnknownToolError
      { error: "Unknown tool: #{tool_name}" }
    rescue StandardError => e
      Rails.logger.error("[AvatarTools] Error executing #{tool_name}: #{e.message}")
      { error: e.message }
    end
  end
end
