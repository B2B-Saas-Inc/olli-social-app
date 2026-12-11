# frozen_string_literal: true

module Ai
  # The avatar's automation tools (spec 13.3). They apply what the REST
  # endpoints apply: the automations module flag, AutomationPolicy and the
  # Automations services. Turning one on is two-turn (13.2 rule 4): it is shown
  # under the reply and happens only when the user's next message confirms it,
  # through confirm_publish. Webhook secrets are never returned (rule 6).
  class AutomationTools
    KIND = "automation_enable"

    LIST_DESCRIPTION = "List the workspace's automations (RSS item or webhook to a Studio image and a scheduled " \
                       "post), each with its sentence, whether it is on, and its last run. Pass automation_id to " \
                       "read one."
    CREATE_DESCRIPTION = "Create an automation (admins only). It is created off; use enable_automation to turn it " \
                         "on. trigger_type rss_item needs rss_feed_id; webhook gets an address and a signing " \
                         "secret the admin sees in the app."
    UPDATE_DESCRIPTION = "Change an automation's name, trigger, template, campaign, prompt use, accounts, timing or " \
                         "Hold for approval (admins only). Give only what changes. An enabled automation that can " \
                         "no longer run is turned off."
    ENABLE_DESCRIPTION = "Turn an automation on (admins only). Nothing changes yet: its sentence and what it will " \
                         "do next are shown to the user, who must reply \"confirm\"; then call confirm_publish."
    DISABLE_DESCRIPTION = "Turn an automation off (admins only). It takes effect at once."
    TEST_DESCRIPTION = "Test an automation (admins only): run it on the newest item, or a sample webhook body. It " \
                       "saves a draft and schedules nothing. The run finishes in the background; read it with " \
                       "get_automation_runs."
    RUNS_DESCRIPTION = "List an automation's recent runs, newest first: what each produced, or the step that " \
                       "failed and why."

    MAX_RUNS = 50
    WRITABLE = %w[name trigger_type rss_feed_id studio_template_id campaign_id prompt_mode schedule_mode
                  hold_for_approval social_account_ids].freeze

    def initialize(workspace:, user:, pending: nil)
      @workspace = workspace
      @user = user
      @pending = pending
    end

    def list(input)
      return gate(:index?) if gate(:index?)
      return act(input, :show?) { |automation| { success: true, automation: summary(automation) } } if input[:automation_id].present?

      automations = @workspace.automations.includes(:rss_feed, :studio_template, :campaign).ordered.to_a
      runs = @workspace.automation_runs.real.this_month(@workspace.tz).count
      { automations: automations.map { |automation| summary(automation) }, enabled: automations.count(&:enabled),
        total: automations.size, runs_this_month: runs }
    end

    def create(input)
      automation = @workspace.automations.build(attributes(input).merge(created_by: @user, enabled: false))
      return gate(:create?, automation) if gate(:create?, automation)
      return failure(automation.errors.full_messages.to_sentence) unless automation.save

      { success: true, message: "Created, and off. #{next_steps(automation)}", automation: summary(automation) }
    end

    def update(input)
      act(input, :update?) do |automation|
        automation.assign_attributes(attributes(input))
        automation.created_by ||= @user
        next failure(automation.errors.full_messages.to_sentence) unless automation.save

        message = "Saved."
        if automation.enabled && automation.readiness_problems.any?
          automation.update!(enabled: false)
          message = "Saved, and turned off: #{automation.readiness_problems.first}"
        end
        { success: true, message: message, automation: summary(automation) }
      end
    end

    # Prepares turning it on; confirm_publish carries it out.
    def enable(input)
      act(input, :enable?) do |automation|
        next failure("It is already on.") if automation.enabled

        problems = automation.readiness_problems
        next failure("It cannot be turned on yet: #{problems.to_sentence}", problems: problems) if problems.any?
        next failure(SocialPublishing::NEEDS_CONVERSATION) unless @pending

        @pending.add("kind" => KIND, "automation_id" => automation.id, "updated_at" => automation.updated_at.iso8601(6))
        { success: true, saved: false, confirmation_required: true, automation: summary(automation),
          message: "Nothing has changed yet. The automation and what it will do next are shown to the user under " \
                   "your reply. Ask them to reply \"confirm\" to turn it on, and end your turn." }
      end
    end

    # Turns on an automation the user has just confirmed, unless it changed since.
    def carry_out_enable(post)
      automation = @workspace.automations.find_by(id: post["automation_id"])
      return failure("That automation was deleted.") unless automation
      return failure("Only a workspace admin can turn on automations.") unless AutomationPolicy.new(@user, automation).enable?
      if automation.updated_at.iso8601(6) != post["updated_at"]
        return failure("That automation changed after you saw it, so it was not turned on. Prepare it again.")
      end

      ::Automations::Toggle.new(automation, user: @user).enable!
      { success: true, message: "Turned on: #{automation.name}.", automation: summary(automation) }
    rescue ::Automations::Toggle::NotReady => e
      failure("It cannot be turned on: #{e.problems.to_sentence}")
    end

    def disable(input)
      act(input, :disable?) do |automation|
        ::Automations::Toggle.new(automation, user: @user).disable!
        { success: true, message: "Turned off.", automation: summary(automation) }
      end
    end

    def test(input)
      act(input, :test?) do |automation|
        problems = automation.readiness_problems - ["Create a signing secret."]
        next failure("It cannot be tested yet: #{problems.to_sentence}") if problems.any?

        run = ::Automations::Trigger.new(automation).test!
        { success: true, message: "Test started. It saves a draft and schedules nothing.", run: run_summary(run) }
      end
    end

    def runs(input)
      act(input, :runs?) do |automation|
        limit = input[:limit].to_i.clamp(1, MAX_RUNS)
        limit = 10 if input[:limit].blank?
        { runs: automation.runs.newest_first.limit(limit).map { |run| run_summary(run) }, total: automation.runs.count }
      end
    end

    # The preview shown under the reply for a prepared turn-on.
    def self.preview(workspace, post)
      automation = workspace.automations.find_by(id: post["automation_id"])
      return "**Turn on an automation** (it was deleted)" unless automation

      ["**Turn on automation: #{automation.name}**", "> #{automation.summary}",
       "**What happens next:** #{new(workspace: workspace, user: nil).send(:next_run, automation)}"].join("\n\n")
    end

    private

    def attributes(input)
      attrs = input.to_h.stringify_keys.slice(*WRITABLE)
      attrs["field_map"] = input[:field_map].to_h.stringify_keys if input[:field_map].present?
      attrs
    end

    def next_steps(automation)
      problems = automation.readiness_problems
      problems.any? ? "Before it can be turned on: #{problems.to_sentence}" : "It is ready to turn on."
    end

    def next_run(automation)
      if automation.webhook?
        "It runs on the next signed request to its webhook address."
      else
        "It runs on the next new item in #{automation.rss_feed&.name.presence || "its feed"}. It does not go back over older items."
      end
    end

    def summary(automation)
      last = automation.runs.newest_first.first
      {
        id: automation.id, name: automation.name, enabled: automation.enabled, trigger_type: automation.trigger_type,
        summary: automation.summary, hold_for_approval: automation.hold_for_approval, schedule_mode: automation.schedule_mode,
        prompt_mode: automation.prompt_mode, rss_feed_id: automation.rss_feed_id, studio_template_id: automation.studio_template_id,
        campaign_id: automation.campaign_id, social_account_ids: automation.social_account_ids,
        runs: automation.runs.real.count, last_run: last && run_summary(last),
        problems: automation.readiness_problems
      }.compact
    end

    def run_summary(run)
      { id: run.id, test: run.test, status: run.status, title: run.title, outcome: run.outcome, draft_id: run.draft_id,
        scheduled_for: run.scheduled_for&.iso8601, failed_step: run.failed_step, created_at: run.created_at.iso8601 }.compact
    end

    def blank = Automation.new(workspace: @workspace)

    def gate(action, record = blank)
      FeatureGate.new(workspace: @workspace, user: @user).module_refusal(:automations) ||
        (failure(refusal_message(action)) unless AutomationPolicy.new(@user, record).public_send(action))
    end

    def act(input, action)
      automation = @workspace.automations.find_by(id: input[:automation_id])
      return gate(:index?) || failure("Automation not found with ID: #{input[:automation_id]}") unless automation

      refusal = gate(action, automation)
      return refusal if refusal

      yield automation
    end

    def refusal_message(action)
      if %i[index? show? runs?].include?(action)
        "You need to be a member of this workspace to see automations."
      else
        "Only a workspace admin can create, change, turn on, test or delete automations."
      end
    end

    def failure(message, **extra)
      { success: false, error: message, **extra }
    end
  end
end
