# frozen_string_literal: true

module Automations
  # Approving a draft a held automation wrote (spec 11.5): it is scheduled on
  # the automation's accounts at the run's planned slot, or at the next open
  # slot if that time has passed. The draft keeps any edits the admin made.
  class Approval
    class Refused < StandardError; end

    attr_reader :warnings

    def initialize(draft, user:)
      @draft = draft
      @user = user
      @run = draft.automation_run
      @warnings = []
    end

    def approve!
      raise Refused, "This draft is not waiting for approval." unless @draft.approval_state == "waiting"
      raise Refused, "The automation that wrote this draft was deleted. Schedule it from Drafts instead." unless @run&.automation

      at = planned_time
      events = compose(at)
      ActiveRecord::Base.transaction do
        @draft.update!(approval_state: "approved", scheduled_for: at)
        @run.update!(status: "scheduled", calendar_event_ids: events.map(&:id), scheduled_for: at)
      end
      events
    end

    private

    def automation = @run.automation

    def planned_time
      return @run.scheduled_for if @run.scheduled_for&.future?

      timing = Timing.new(automation).call
      raise Refused, Timing::NO_SLOT.sub(", so the post is waiting in Drafts", "") if timing.none?

      timing.now ? nil : timing.at
    end

    def compose(at)
      composer = ::Social::Composer.new(workspace: @draft.workspace, user: @user)
      events = composer.call(account_ids: automation.social_account_ids, content: @draft.content, scheduled_for: at&.iso8601,
                             media_items: @draft.media_items, campaign: @draft.workspace_campaign)
      @warnings = composer.warnings
      events
    end
  end
end
