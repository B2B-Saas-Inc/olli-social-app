# frozen_string_literal: true

module Recurring
  class LinkedinSyncAllJob < ApplicationJob
    queue_as :default

    def perform
      Integration.where(platform: "linkedin", status: :active).find_each do |integration|
        LinkedinSyncJob.perform_later(integration.workspace_id)
      end
      Rails.logger.info("[LinkedinSyncAllJob] Enqueued sync for #{Integration.where(platform: "linkedin", status: :active).count} workspaces")
    end
  end
end
