# frozen_string_literal: true

module Recurring
  # Weekly upkeep of each active workspace's context store, where agents are
  # on: retires insights past their date, re-syncs settings, asks the context
  # steward to update the voice card of anyone who has posted since theirs was
  # written, and asks the analytics agent to update the insights once a
  # network has enough posts with numbers.
  class AgentContextUpkeepJob < ApplicationJob
    queue_as :low_priority

    ACTIVE_WITHIN = 30.days

    def perform
      expire_insights
      active_workspace_ids.each do |workspace_id|
        workspace = Workspace.find_by(id: workspace_id)
        next unless workspace

        steward(workspace) if Agents::Control.allowed?(Agents::ContextSteward.agent_name, workspace)
        analytics(workspace) if Agents::Control.allowed?(Agents::Analytics.agent_name, workspace)
      end
    end

    private

    def steward(workspace)
      ContextStore::Sync.new(workspace).call
      authors = authors_needing_cards(workspace)
      Agents::ContextStewardJob.perform_later(workspace.id, authors) if authors.any?
    end

    def analytics(workspace)
      Agents::AnalyticsJob.perform_later(workspace.id) if Agents::Analytics.enough_data?(workspace)
    end

    def expire_insights
      ContextEntry.where(status: "active").where(expires_at: ..Time.current).find_each do |entry|
        ContextStore.retire(entry, by: :system, reason: "expired")
      end
    end

    def active_workspace_ids
      CalendarEvent.status_published.where(published_at: ACTIVE_WITHIN.ago..).distinct.pluck(:workspace_id)
    end

    # Authors with a new post since their voice card, or with enough posts and
    # no card yet. At most five a week per workspace.
    def authors_needing_cards(workspace)
      cards = workspace.context_entries.current.where(kind: "voice", source_ref: "voice_card")
                       .group(:author_id).maximum(:created_at)
      latest = CalendarEvent.status_published.where(workspace: workspace, published_at: ACTIVE_WITHIN.ago..)
                            .group(:user_id).maximum(:published_at)
      latest.filter_map { |user_id, posted_at| user_id if cards[user_id].nil? || posted_at > cards[user_id] }
            .first(5)
    end
  end
end
