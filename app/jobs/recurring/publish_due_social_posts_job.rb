# frozen_string_literal: true

module Recurring
  class PublishDueSocialPostsJob < ApplicationJob
    queue_as :integrations

    def perform
      Social::Dispatcher.dispatch_due
      ScheduledEngagement.where(status: "sending", updated_at: ...Social::Dispatcher::STUCK_AFTER.ago)
                         .update_all(status: "unconfirmed", updated_at: Time.current)
      ScheduledEngagement.due.find_each { |action| DeliverEngagementJob.perform_later(action.id) }
    end
  end
end
