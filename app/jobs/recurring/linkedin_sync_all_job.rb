# frozen_string_literal: true

module Recurring
  class LinkedinSyncAllJob < ApplicationJob
    queue_as :default

    def perform
      workspace_ids = Integration.where(platform: "linkedin", status: :active).distinct.pluck(:workspace_id)
      workspace_ids.each { |workspace_id| LinkedinSyncJob.perform_later(workspace_id) }
      Rails.logger.info("[LinkedinSyncAllJob] Enqueued sync for #{workspace_ids.size} workspaces")
    end
  end
end
