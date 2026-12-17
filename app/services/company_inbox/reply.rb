# frozen_string_literal: true

module CompanyInbox
  class Reply
    class Refused < StandardError; end
    class Conflict < StandardError; end

    def self.call(thread, member, text:, request_id:)
      box = thread.company_mailbox
      raise Refused, "Enter a nonblank reply of at most 1,000 characters." unless text.is_a?(String) && text.present? && text.size <= 1000

      raise Refused, "Threads replies are limited to 500 characters." if box.platform == "threads" && text.size > 500
      raise Refused, "Bluesky replies are limited to 300 characters." if box.platform == "bluesky" && thread.kind == "comments" && text.size > 300

      unless request_id.is_a?(String) && request_id.match?(/\A[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}\z/i)
        raise Refused, "A valid request ID is required."
      end

      attempt = box.with_lock do
        authorize!(thread, member)
        old = thread.company_messages.find_by(request_id: request_id)
        if old
          raise Conflict unless old.body == text && old.author_id == member.user_id

          return old
        end
        reason = thread.reload.reply_block(member)
        raise Refused, reason if reason

        thread.company_messages.create!(
          request_id: request_id, author_id: member.user_id, body: text,
          occurred_at: Time.current, direction: "outbound", outcome: "sending"
        )
      end

      # The reservation is committed before any external write. A crash at any
      # point after this cannot cause an automatic retry of the private message.
      box.with_lock do
        authorize!(thread, member)
        reason = thread.reload.reply_block(member, except_attempt: attempt.id)
        raise Refused, reason if reason

        external_id = box.adapter.send_reply(thread, text)
        attempt.update!(outcome: external_id.present? ? "confirmed" : "uncertain", external_id: external_id)
        thread.update!(last_activity_at: [thread.last_activity_at, attempt.occurred_at].max)
      end
      attempt
    rescue Pundit::NotAuthorizedError, Refused
      attempt&.update!(outcome: "rejected")
      raise
    rescue Faraday::Error, JSON::ParserError, KeyError, Social::PublishError => e
      definite = e.respond_to?(:response_status) && [400, 401, 403, 404, 422, 429].include?(e.response_status)
      attempt.update!(outcome: definite ? "rejected" : "uncertain")
      if e.respond_to?(:response_status)
        box.destroy! if e.response_status == 401
        # A refused send does not prove the separate read permission was revoked.
        box.update!(responders: []) if e.response_status == 403
      end
      attempt
    end

    def self.authorize!(thread, member)
      box = thread.company_mailbox
      unless member.reload.status_active? && member.workspace_id == box.workspace_id && member.user.disabled_at.nil? &&
             box.enabled? && box.readers.include?(member.id) && box.responders.include?(member.id) && box.writable?(thread.kind)
        raise Pundit::NotAuthorizedError
      end
    end
  end
end
