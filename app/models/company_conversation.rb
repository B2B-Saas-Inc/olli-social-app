# frozen_string_literal: true

class CompanyConversation < ApplicationRecord
  belongs_to :company_mailbox
  has_many :company_messages, dependent: :delete_all

  # What a reviewer sees. name is what to show; peer stays the network's own identifier.
  def summary(membership, preview: false)
    read_at = read_through[membership.id]
    latest = company_messages.order(occurred_at: :desc).first if preview
    { id: id, mailbox_id: company_mailbox_id, peer: peer, name: name.presence || peer, avatar: avatar,
      at: last_activity_at, public_reply: kind == "comments", title: title, url: url,
      preview: latest && { text: latest.body.to_s.truncate(140), outbound: latest.direction == "outbound" },
      last_inbound_at: last_inbound_at&.iso8601(6),
      unread: last_inbound_at.present? && (!read_at || Time.iso8601(read_at) < last_inbound_at),
      reply_block: reply_block(membership) }
  end

  def reply_block(membership, except_attempt: nil)
    box = company_mailbox
    return "You have review access only." unless box.responders.include?(membership.id)

    unless box.writable?(kind)
      return "You have review access only." unless kind == "comments"

      return "Replying needs one more permission. Reconnect this account in Settings > Integrations."
    end
    return "A customer must message this account first." unless last_inbound_at

    if kind == "messages"
      if box.platform == "twitter" && !company_messages.exists?(direction: "outbound", outcome: "confirmed")
        return "Review only: this X conversation has no confirmed company reply in the available history."
      end
      return "The 24-hour reply window has closed." if %w[facebook instagram].include?(box.platform) && last_inbound_at <= 24.hours.ago
    end

    if company_messages.where.not(id: except_attempt).exists?(outcome: %w[sending uncertain])
      return "Check conversation: an earlier reply has not been confirmed."
    end

    nil
  end
end
