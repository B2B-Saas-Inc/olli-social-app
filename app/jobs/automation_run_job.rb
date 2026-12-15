# frozen_string_literal: true

# Does the steps of one automation run (spec 7.4) away from the request or the
# feed sync that started it.
class AutomationRunJob < ApplicationJob
  queue_as :default

  def perform(run_id)
    run = AutomationRun.find_by(id: run_id)
    return unless run

    Automations::Runner.new(run).call
  end
end
