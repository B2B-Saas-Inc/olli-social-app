# frozen_string_literal: true

module ContextStore
  # Who changed the context store, and the event log that keeps each change.
  # +by+ is a User, an AgentRun or :system.
  module Journal
    module_function

    def actor_attributes(by)
      case by
      when User then { created_by: by }
      when AgentRun then { agent_run: by, created_by_agent: by.agent }
      else {}
      end
    end

    def log(entry, action, by, note: nil)
      actor_type, actor_id = case by
                             when User then ["user", by.id]
                             when AgentRun then ["agent", by.agent]
                             else ["system", nil]
                             end
      entry.events.create!(workspace_id: entry.workspace_id, action: action, actor_type: actor_type,
                           actor_id: actor_id, agent_run: (by if by.is_a?(AgentRun)), note: note,
                           created_at: Time.current)
    end
  end
end
