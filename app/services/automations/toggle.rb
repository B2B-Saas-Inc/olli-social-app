# frozen_string_literal: true

module Automations
  # Turning an automation on and off (spec 7.4, 12.2). Turning on checks the
  # template, campaign, accounts and feed or webhook first.
  class Toggle
    class NotReady < StandardError
      attr_reader :problems

      def initialize(problems)
        @problems = problems
        super(problems.first)
      end
    end

    def initialize(automation, user: nil)
      @automation = automation
      @user = user
    end

    def enable!
      problems = @automation.readiness_problems
      raise NotReady, problems if problems.any?

      @automation.update!(enabled: true, enabled_at: Time.current, consecutive_failures: 0)
      track("automation_enabled")
      @automation
    end

    def disable!
      @automation.update!(enabled: false)
      @automation
    end

    # After three failed runs in a row: off, and admins are told.
    def disable_after_failures!
      @automation.update!(enabled: false)
      NotificationService.new(workspace: @automation.workspace).notify_admins(
        title: "#{@automation.name} was turned off",
        body: "It failed #{Automation::FAILURE_LIMIT} times in a row. Check Recent runs, fix the step that failed, and turn it on again.",
        notification_type: "automation_disabled", link: "/automations?id=#{@automation.id}",
        metadata: { automation_id: @automation.id }
      )
    rescue StandardError => e
      Rails.logger.warn("[Automations::Toggle] disable notice not sent: #{e.class}")
    end

    private

    def track(event)
      PosthogService.capture(distinct_id: (@user || @automation.created_by)&.id, event: event, properties: {
                               workspace_id: @automation.workspace_id, trigger_type: @automation.trigger_type,
                               held: @automation.hold_for_approval
                             })
    rescue StandardError
      nil
    end
  end
end
