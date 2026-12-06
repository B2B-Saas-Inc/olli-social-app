# frozen_string_literal: true

class CompanyInboxSweepJob < ApplicationJob
  def perform
    CompanyMailbox.find_each do |box|
      box.with_lock do
        unless CompanyMailbox.eligible?(box.social_account)
          box.destroy!
          next
        end
        threads = box.company_conversations
        CompanyMessage.where(company_conversation: threads, occurred_at: ...7.days.ago).delete_all
        threads.where.missing(:company_messages).delete_all
        CompanyInboxSyncJob.perform_later(box.id) if box.enabled? && !box.retry_at&.future?
      end
    end
  end
end
