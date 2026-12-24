# frozen_string_literal: true

# Sends the next message to one person: the first one, or the answer to theirs.
class CommentCampaignJob < ApplicationJob
  queue_as :integrations
  retry_on CommentCampaigns::Messenger::RateLimited, wait: 5.minutes, attempts: 6

  def perform(contact_id, message_id = nil)
    contact = CommentCampaignContact.find_by(id: contact_id)
    return unless contact

    messenger = CommentCampaigns::Messenger.new(contact)
    message_id ? messenger.answer(message_id) : messenger.start
  end
end
