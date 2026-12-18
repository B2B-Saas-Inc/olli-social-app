# frozen_string_literal: true

module Agents
  # Things that happen in the app and start an agent without a person
  # (trigger "event"). Each event queues an EventJob, a little later so that a
  # burst of the same event is handled once. The job decides whether the
  # agent is needed at all; most events start nothing.
  #
  # - post_published: the author's voice card is refreshed once they have
  #   VoiceCardRefresh::NEW_POSTS new posts since it (Social::Publisher).
  # - writing_sample_added: the author's voice card is refreshed (WritingSample).
  # - metrics_synced: the analytics agent updates its insights once enough new
  #   posts have numbers (PostMetricsSyncJob, LinkedinSyncJob).
  #
  # Changed AI settings re-sync the context store at once (ContextStore::SyncJob),
  # and a new RSS item can start the writers through an automation.
  module Events
    WAIT = {
      "post_published" => 15.minutes,
      "writing_sample_added" => 10.minutes,
      "metrics_synced" => 0.seconds
    }.freeze

    module_function

    # Queues the event. Never raises: the caller's work must not depend on it.
    def emit(name, workspace_id:, user_id: nil)
      wait = WAIT.fetch(name.to_s)
      (wait.positive? ? EventJob.set(wait: wait) : EventJob).perform_later(name.to_s, workspace_id, user_id)
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { agent_event: name, workspace_id: workspace_id })
      nil
    end
  end
end
