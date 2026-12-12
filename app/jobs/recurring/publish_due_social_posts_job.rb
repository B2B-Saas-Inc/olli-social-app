# frozen_string_literal: true

module Recurring
  class PublishDueSocialPostsJob < ApplicationJob
    # Its own queue and worker (config/queue.yml), so slow sends never delay it.
    queue_as :dispatch

    def perform
      Social::Dispatcher.dispatch_due
      ScheduledEngagement.where(status: "sending", updated_at: ...Social::Dispatcher::STUCK_AFTER.ago)
                         .update_all(status: "unconfirmed", updated_at: Time.current)
      SlackAmplification.where(status: "sending", updated_at: ...Social::Dispatcher::STUCK_AFTER.ago)
                        .update_all(status: "unconfirmed", updated_at: Time.current)
      SlackAmplification.ready.find_each { |request| DeliverSlackAmplificationJob.perform_later(request.id) }
      ScheduledEngagement.due.find_each { |action| DeliverEngagementJob.perform_later(action.id) }
    end
  end
end
