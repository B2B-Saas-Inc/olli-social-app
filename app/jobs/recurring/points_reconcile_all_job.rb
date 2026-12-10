# frozen_string_literal: true

module Recurring
  class PointsReconcileAllJob < ApplicationJob
    queue_as :low_priority

    def perform
      Workspace.active.pluck(:id).each { |id| PointsReconcileJob.perform_later(id) }
    end
  end
end
