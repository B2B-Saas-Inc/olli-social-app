# frozen_string_literal: true

class CompanyConversation < ApplicationRecord
  belongs_to :company_mailbox
  has_many :company_messages, dependent: :delete_all

  def reply_block(membership, except_attempt: nil)
    box = company_mailbox
    return "You have review access only." unless box.responders.include?(membership.id) && box.writable?
    return "A customer must message this account first." unless last_inbound_at

    if box.platform == "twitter" && !company_messages.exists?(direction: "outbound", outcome: "confirmed")
      return "Review only: this X conversation has no confirmed company reply in the available history."
    end
    return "The 24-hour reply window has closed." if %w[facebook instagram].include?(box.platform) && last_inbound_at <= 24.hours.ago

    if company_messages.where.not(id: except_attempt).exists?(outcome: %w[sending uncertain])
      return "Check conversation: an earlier reply has not been confirmed."
    end

    nil
  end
end
