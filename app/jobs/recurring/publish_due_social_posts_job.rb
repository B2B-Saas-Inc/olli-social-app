# frozen_string_literal: true

module Recurring
  class PublishDueSocialPostsJob < ApplicationJob
    queue_as :integrations

    def perform
      Social::Dispatcher.dispatch_due
    end
  end
end
