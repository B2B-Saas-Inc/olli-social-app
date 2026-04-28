# frozen_string_literal: true

# AvatarIntentRouter — Selects a relevant subset of tools based on message intent.
#
# Reduces tool context window overhead by only sending relevant tools to the LLM.
# Uses keyword matching to infer intent from the user's message, then returns a
# scoped ::RubyPi::Tools::Registry containing only the matching tool categories.
#
# If no intent keywords are matched, the full registry is returned so the LLM
# can still access any tool it needs (graceful fallback).
#
# Categories mapped:
#   :campaigns  — campaign management keywords
#   :drafts     — post/draft creation and editing keywords
#   :calendar   — scheduling and calendar keywords
#   :analytics  — metrics, performance, and engagement keywords
#   :content    — content generation and writing keywords
#   :icps       — audience targeting and persona keywords
#   :linkedin   — LinkedIn-specific keywords
#   :workspace  — workspace settings, brand, and team keywords
#
# Usage:
#   registry = AvatarToolRegistry.registry_for(user: user, workspace: workspace)
#   router = AvatarIntentRouter.new(registry)
#   scoped = router.route("Create a LinkedIn post for next Tuesday")
#   # => Registry subset with :drafts, :calendar, :linkedin tools only
#
#   scoped = router.route("Hello!")
#   # => Full registry (no intent matched)

module Ai
  class AvatarIntentRouter
    # Maps tool categories to arrays of keywords that indicate user intent.
    # Each keyword is checked for substring inclusion in the lowercased message.
    # Multiple categories can match a single message (e.g., "schedule a LinkedIn post"
    # matches :calendar, :drafts, and :linkedin).
    INTENT_MAP = {
      campaigns: %w[campaign campaigns],
      drafts: %w[post draft write create edit publish approve],
      calendar: %w[schedule scheduled reschedule calendar when date time upcoming],
      analytics: %w[analytics metrics performance engagement stats leaderboard visitor sessions],
      content: %w[generate content suggest hashtag repurpose writing sample compose prompt tone],
      icps: %w[icp audience target persona customer profile],
      linkedin: %w[linkedin amplif],
      workspace: %w[workspace setting brand voice industry product team member asset notification integration onboarding]
    }.freeze

    # @param registry [::RubyPi::Tools::Registry] The full tool registry to subset from.
    def initialize(registry)
      @registry = registry
    end

    # Routes a user message to a subset of tools based on detected intent keywords.
    #
    # Scans the message for keywords from INTENT_MAP. If one or more categories match,
    # returns a new Registry containing only tools from those categories. If no keywords
    # match, returns the full registry as a fallback.
    #
    # @param message [String] The user's natural language message.
    # @return [::RubyPi::Tools::Registry] A registry subset (or full registry if no match).
    def route(message)
      matched_categories = infer_categories(message.downcase)

      # Fallback: return the full registry when no intent is detected,
      # so the LLM can still use any tool it deems appropriate.
      return @registry if matched_categories.empty?

      # Collect all tool names from matched categories and build a subset registry
      tool_names = matched_categories.flat_map { |cat| @registry.by_category(cat).map(&:name) }
      @registry.subset(tool_names)
    end

    # Returns all categories that matched the given message, useful for debugging.
    #
    # @param message [String] The user's natural language message.
    # @return [Array<Symbol>] Matched category symbols.
    def matched_categories(message)
      infer_categories(message.downcase)
    end

    private

    # Scans the lowercased message for keyword matches from INTENT_MAP.
    #
    # @param message [String] The lowercased user message.
    # @return [Array<Symbol>] Categories whose keywords appear in the message.
    def infer_categories(message)
      INTENT_MAP.each_with_object([]) do |(category, keywords), matched|
        matched << category if keywords.any? { |kw| message.include?(kw) }
      end
    end
  end
end
