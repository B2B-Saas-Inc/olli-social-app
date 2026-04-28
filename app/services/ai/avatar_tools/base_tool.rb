# frozen_string_literal: true

module Ai
  module AvatarTools
    # Base class for all avatar tool implementations.
    #
    # Each tool subclass must implement:
    #   - self.tool_name   -> String identifier used in the execute dispatch
    #   - self.definition  -> Hash with the JSON schema for the AI function call
    #   - #call(input)     -> Hash result of executing the tool
    #
    # Tools receive a context hash at initialization containing :workspace and :user,
    # giving them access to the current tenant and actor without global state.
    class BaseTool
      attr_reader :workspace, :user

      # Initialise the tool with the current execution context.
      #
      # @param workspace [Workspace] the active workspace (tenant scope)
      # @param user [User] the authenticated user invoking the tool
      def initialize(workspace:, user:)
        @workspace = workspace
        @user = user
      end

      # Machine-readable tool name derived from the class name.
      # Override in subclasses if the convention does not fit.
      #
      # @return [String] e.g. "get_campaigns"
      def self.tool_name
        name.demodulize.underscore
      end

      # JSON schema definition for the AI function-calling interface.
      # Must be implemented by every subclass.
      #
      # @return [Hash] with :name, :description, :parameters keys
      def self.definition
        raise NotImplementedError, "#{name} must implement .definition"
      end

      # Execute the tool with the given input parameters.
      # Must be implemented by every subclass.
      #
      # @param input [Hash] parameters from the AI function call
      # @return [Hash] result data
      def call(input)
        raise NotImplementedError, "#{self.class.name} must implement #call"
      end
    end
  end
end
