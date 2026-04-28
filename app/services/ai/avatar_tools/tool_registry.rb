# frozen_string_literal: true

module Ai
  module AvatarTools
    # Registry that discovers and indexes all avatar tool classes.
    #
    # Tools are auto-discovered by scanning descendants of BaseTool.
    # Rails eager-loads classes in production; in development the registry
    # eagerly loads the avatar_tools directory on first access so that
    # all tool classes are available.
    #
    # Usage:
    #   ToolRegistry.definitions          # => Array of definition Hashes
    #   ToolRegistry.find("get_campaigns") # => Ai::AvatarTools::GetCampaigns
    class ToolRegistry
      class UnknownToolError < StandardError; end

      class << self
        # Return all registered tool classes.
        #
        # @return [Array<Class>] subclasses of BaseTool
        def all_tools
          ensure_loaded!
          BaseTool.descendants.sort_by(&:tool_name)
        end

        # Collect JSON schema definitions from every registered tool.
        #
        # @return [Array<Hash>]
        def definitions
          all_tools.map(&:definition)
        end

        # Look up a tool class by its machine name.
        #
        # @param name [String] e.g. "get_campaigns"
        # @return [Class] the matching tool class
        # @raise [UnknownToolError] when no tool matches
        def find(name)
          tool = all_tools.detect { |t| t.tool_name == name }
          raise UnknownToolError, "Unknown tool: #{name}" unless tool

          tool
        end

        private

        # Ensure all tool files are loaded (needed in development where
        # eager loading may be off).
        def ensure_loaded!
          return if @loaded

          Dir[File.join(__dir__, "*.rb")].each do |file|
            next if file.end_with?("base_tool.rb", "tool_registry.rb")
            require file
          end
          @loaded = true
        end
      end
    end
  end
end
