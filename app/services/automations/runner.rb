# frozen_string_literal: true

module Automations
  # Runs the five steps of spec 7.1 for one run, in order. A step that fails
  # stops the run, records the step and the error, tells the creator, and
  # creates nothing further; three failures in a row turn the automation off
  # (7.4). A test run saves a draft and schedules nothing (7.2).
  class Runner
    # Errors whose message is written for people and can be shown as it is.
    SHOWN = [Source::Missing, Writer::Failed, ::Social::Composer::Invalid, ::Posting::WindowCheck::Refused,
             ::Studio::RenderSaver::Refused, ActiveRecord::RecordInvalid, ActiveRecord::RecordNotFound].freeze
    GENERIC = "Something went wrong at this step. Try again, or test the automation to see more."

    def initialize(run)
      @run = run
      @automation = run.automation
      @workspace = run.workspace
    end

    def call
      return @run if @run.finished?

      source = step(1) { start }
      render = step(2) { make_image(source) }
      content, = step(3) { writer.call(source, advance: !@run.test) }
      media = step(4) { [{ "asset_id" => render.asset_id }] }
      step(5) { finish(content, media) }
      succeeded
    rescue StepFailed
      @run
    end

    private

    class StepFailed < StandardError; end

    def step(number)
      yield
    rescue StandardError => e
      fail_at(number, e)
      raise StepFailed
    end

    def writer
      @writer ||= @automation.agents_write? ? AgentWriter.new(@automation) : Writer.new(@automation)
    end

    def start
      unless @automation.created_by
        raise Source::Missing,
              "The person who made this automation has left the workspace. An admin needs to save it again."
      end

      source = source_for_run
      source.check!
      @run.update!(title: source.title.to_s.slice(0, 255))
      source
    end

    def source_for_run
      return Source.from_rss(@run.rss_feed_item) if @run.rss_feed_item
      return Source.from_payload(@automation, @run.payload) if @run.payload.present?

      Source.sample(@automation)
    end

    def make_image(source)
      template = @automation.studio_template
      raise Source::Missing, "Choose a Studio template." unless template
      raise Source::Missing, Automation::NO_STUDIO_PLAN unless @automation.studio_in_plan?

      drawer = ::Studio::ServerRender.new(template: template)
      values = if source.rss_feed_item
                 drawer.values_for_feed_item(source.rss_feed_item)
               else
                 drawer.values_for_item(title: source.title,
                                        url: source.url, summary: source.summary, image_url: source.image_url)
               end
      files = drawer.call(values: values)
      result = ::Studio::RenderSaver.new(template: template, user: @automation.created_by)
                                    .save!(files: files, values: values, feed_item: source.rss_feed_item)
      @run.update!(studio_render: result.render)
      result.render
    end

    def finish(content, media)
      return save_draft(content, media, status: "drafted") if @run.test
      return hold(content, media) if @automation.holds_for_approval?

      # A next-open-slot post finds and takes its slot under the workspace's
      # slot lock. Other modes publish now or at a fixed time, outside it, so
      # a post sent now is never claimed inside an open transaction.
      return finish_on_time(content, media) unless @automation.schedule_mode == "next_open_slot"

      ::Posting::Slots.booking(@workspace) { finish_on_time(content, media) }
    end

    def finish_on_time(content, media)
      timing = Timing.new(@automation).call
      return save_draft(content, media, status: "drafted", reason: timing.reason) if timing.none?

      schedule(content, media, timing.now ? nil : timing.at)
      ::Posting::Telemetry.next_slot_used("automation", workspace: @workspace, user: @automation.created_by) if timing.slot
    end

    def hold(content, media)
      timing = Timing.new(@automation).call
      draft = save_draft(content, media, status: "held", approval: "waiting", at: timing.at)
      NotificationService.new(workspace: @workspace).notify_admins(
        title: "A post from #{@automation.name} is waiting for approval",
        body: @run.title, notification_type: "automation_draft_waiting", link: "/drafts?approval=waiting",
        metadata: { automation_id: @automation.id, draft_id: draft.id }
      )
    end

    def save_draft(content, media, status:, approval: "none", at: nil, reason: nil)
      draft = @workspace.drafts.create!(user: @automation.created_by, content: content, campaign_id: @automation.campaign_id,
                                        media_items: media, automation_run: @run, approval_state: approval,
                                        agent_run: writer.agent_run)
      @run.update!(draft: draft, status: status, scheduled_for: at, error: reason)
      draft
    end

    def schedule(content, media, at)
      composer = ::Social::Composer.new(workspace: @workspace, user: @automation.created_by)
      events = composer.call(account_ids: @automation.social_account_ids, content: content, scheduled_for: at&.iso8601,
                             media_items: media, campaign: @automation.campaign)
      @run.update!(status: "scheduled", calendar_event_ids: events.map(&:id), scheduled_for: at)
    end

    def succeeded
      @run.update!(finished_at: Time.current)
      @automation.update!(last_run_at: Time.current, consecutive_failures: 0) unless @run.test
      track
      @run
    end

    def fail_at(number, error)
      Rails.logger.error("[Automations::Runner] run #{@run.id} step #{number}: #{error.class}: #{error.message}") unless shown?(error)
      @run.update!(status: "failed", failed_step: number, error: shown?(error) ? error.message.to_s.slice(0, 500) : GENERIC,
                   finished_at: Time.current)
      track
      return if @run.test

      @automation.update!(last_run_at: Time.current, consecutive_failures: @automation.consecutive_failures + 1)
      tell_creator(number)
      Toggle.new(@automation).disable_after_failures! if @automation.consecutive_failures >= Automation::FAILURE_LIMIT
    end

    def shown?(error) = SHOWN.any? { |kind| error.is_a?(kind) } || error.class.name.to_s.start_with?("Ai::")

    def tell_creator(number)
      return unless @automation.created_by

      NotificationService.new(workspace: @workspace).notify(
        user: @automation.created_by, title: "#{@automation.name} stopped at step #{number}",
        body: @run.error, notification_type: "automation_failed", link: "/automations?id=#{@automation.id}",
        metadata: { automation_id: @automation.id, run_id: @run.id }
      )
    rescue StandardError => e
      Rails.logger.warn("[Automations::Runner] failure notice not sent: #{e.class}")
    end

    def track
      ProductEvent.capture("automation_run", user: @automation.created_by, workspace: @workspace, properties: {
                             trigger_type: @automation.trigger_type, status: @run.status,
                             failed_step: @run.failed_step, held: @run.status == "held", test: @run.test
                           })
    end
  end
end
