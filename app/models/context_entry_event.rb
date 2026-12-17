# frozen_string_literal: true

# What happened to a context entry, and who or what did it.
class ContextEntryEvent < ApplicationRecord
  ACTIONS = %w[added proposed approved rejected retired superseded].freeze
  ACTOR_TYPES = %w[user agent system].freeze

  belongs_to :context_entry
  belongs_to :workspace
  belongs_to :agent_run, optional: true

  validates :action, inclusion: { in: ACTIONS }
  validates :actor_type, inclusion: { in: ACTOR_TYPES }
end
