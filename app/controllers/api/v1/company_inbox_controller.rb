# frozen_string_literal: true

module Api
  module V1
    class CompanyInboxController < BaseController
      require_module :social_inbox
      require_module :company_social_inbox
      before_action :human_member!
      rescue_from CompanyInbox::Reply::Refused do |e|
        render_error(e.message, code: "reply_blocked")
      end
      rescue_from CompanyInbox::Reply::Conflict do
        render_error("This request ID has already been used.", status: :conflict)
      end

      def mailboxes
        admin = current_membership.role_admin?
        raise Pundit::NotAuthorizedError unless admin || granted.exists?

        selected = Social::CompanyPages.new(current_workspace).chosen
        rows = CompanyMailbox::PLATFORMS.flat_map do |platform|
          accounts = current_workspace.social_accounts.where(platform: platform, account_type: "organization", external_id: selected[platform])
          accounts = accounts.where(id: granted.select(:social_account_id)) unless admin
          cards = accounts.map { |account| card(account, admin) }
          cards.empty? ? [{ platform: platform, status: unavailable(platform) }] : cards
        end
        members = admin ? active_members : []
        render json: { data: rows, admin: admin, members: members }
      end

      def configure
        raise Pundit::NotAuthorizedError unless current_membership.role_admin?

        account = current_workspace.social_accounts.find(params[:id])
        if request.delete?
          boxes.where(social_account_id: account.id).delete_all
          return head :no_content
        end
        raise Pundit::NotAuthorizedError unless params[:confirm_company] == true && CompanyMailbox.eligible?(account)

        readers, responders = params.values_at(:readers, :responders)
        return render_error("Invalid grants.") unless [readers, responders].all? { |a| a.is_a?(Array) && a.all?(String) }

        ids = current_workspace.workspace_memberships.active_members.where(id: readers).pluck(:id)
        unless readers.is_a?(Array) && responders.is_a?(Array) && readers.present? &&
               (readers - ids).empty? && (responders - readers).empty?
          return render_error("Select active reviewers and give reply access only to reviewers.")
        end

        box = boxes.find_or_initialize_by(social_account: account)
        box.update!(external_id: account.external_id, platform: account.platform, readers: readers.uniq, responders: responders.uniq)
        head :no_content
      rescue ActiveRecord::RecordNotUnique
        render_error("This company account is already assigned to a mailbox.", status: :conflict)
      end

      def conversations
        permitted = readable_boxes
        permitted = permitted.select { |box| box.id == params[:mailbox_id] } if params[:mailbox_id].present?
        list = CompanyConversation.where(company_mailbox_id: permitted.map(&:id), last_activity_at: 7.days.ago..).includes(:company_mailbox)
        list = list.joins(:company_mailbox).where(company_mailboxes: { platform: params[:platform] }) if params[:platform].present?
        if params[:unread] == "true"
          list = list.where("last_inbound_at > COALESCE((read_through ->> ?)::timestamp, '-infinity'::timestamp)", current_membership.id)
        end
        page(list, :last_activity_at) { |row| summary(row) }
      end

      def messages
        row = conversation
        page(row.company_messages.where(occurred_at: 7.days.ago..), :occurred_at, conversation: summary(row)) do |msg|
          { id: msg.id, text: msg.body, direction: msg.direction, at: msg.occurred_at, outcome: msg.outcome }
        end
      end

      def read
        row = conversation
        row.with_lock do
          seen = Time.iso8601(params.require(:seen_through))
          return render_error("Invalid read marker.") if row.last_inbound_at.nil? || seen > row.last_inbound_at

          previous = row.read_through[current_membership.id]
          return head :no_content if previous && Time.iso8601(previous) >= seen

          row.update!(read_through: row.read_through.merge(current_membership.id => seen.iso8601(6))) if row.last_inbound_at
        end
        head :no_content
      rescue ArgumentError
        render_error("Invalid read marker.")
      end

      def reply
        payload = request.request_parameters.except("company_inbox")
        return render_error("Send only text and request_id.") unless (payload.keys - %w[text request_id]).empty?

        msg = CompanyInbox::Reply.call(conversation, current_membership, text: payload["text"], request_id: payload["request_id"])
        render json: { data: { id: msg.id, outcome: msg.outcome } }
      end

      private

      def human_member!
        response.headers["Cache-Control"] = "private, no-store"
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        forbidden if !current_membership || api_key_request? || impersonator_id
      end

      def active_members
        current_workspace.workspace_memberships.active_members.includes(:user).map do |member|
          { id: member.id, name: member.user.display_name.presence || member.user.email }
        end
      end

      def boxes
        CompanyMailbox.where(workspace: current_workspace)
      end

      def granted
        boxes.where("? = ANY(readers)", current_membership.id)
      end

      def readable_boxes
        raise Pundit::NotAuthorizedError unless granted.exists?

        granted.select(&:enabled?)
      end

      def conversation
        CompanyConversation.where(company_mailbox_id: readable_boxes.map(&:id), last_activity_at: 7.days.ago..).find(params[:id])
      end

      def unavailable(platform)
        return "Public replies and mentions · Setup required" if platform == "threads"
        return "Public video comments · Setup required" if platform == "youtube"
        return "Page DMs require LinkedIn partner access" if platform == "linkedin"

        "Setup required"
      end

      def card(account, admin)
        box = boxes.find_by(social_account: account)
        status = if !account.connected? then "Reconnect"
                 elsif !box&.enabled? then unavailable(account.platform)
                 elsif box.retry_at || (box.last_sync_at && box.last_sync_at < 30.minutes.ago) then "Sync delayed"
                 elsif box.last_sync_at then "Receiving"
                 else "Initial sync pending"
                 end
        result = { id: box&.id, account_id: account.id, name: account.name, platform: account.platform,
                   status: status, last_sync_at: box&.last_sync_at }
        if admin
          if account.platform == "linkedin" && account.external_id.match?(/\A\d+\z/)
            result[:page_url] = "https://www.linkedin.com/company/#{account.external_id}/"
          end
          if %w[threads youtube bluesky].include?(account.platform) && account.user_id == current_user.id && CompanyMailbox.approved?(account, "read")
            result[:reconnect] = (CompanyMailbox.requested(account) - account.integration.scopes.to_a).any?
          end
          result[:x_reconnect] = account.platform == "twitter" && account.user_id == current_user.id &&
                                 CompanyMailbox.approved?(account, "read") &&
                                 (account.integration.scopes.to_a.exclude?("dm.read") ||
                                  (CompanyMailbox.approved?(account, "write") && account.integration.scopes.to_a.exclude?("dm.write")))
          result.merge!(configurable: CompanyMailbox.eligible?(account).present?, readers: box&.readers || [], responders: box&.responders || [])
        end
        result
      end

      def summary(row)
        read_at = row.read_through[current_membership.id]
        { id: row.id, mailbox_id: row.company_mailbox_id, peer: row.peer, at: row.last_activity_at,
          public_reply: %w[threads youtube].include?(row.company_mailbox.platform),
          last_inbound_at: row.last_inbound_at&.iso8601(6),
          unread: row.last_inbound_at.present? && (!read_at || Time.iso8601(read_at) < row.last_inbound_at),
          reply_block: row.reply_block(current_membership) }
      end

      # (time, UUID) is a stable tie breaker even when a provider batches events.
      def page(scope, column, **extra, &)
        if params[:before].present?
          at, id = params[:before].to_s.split("|", 2)
          return render_error("Invalid cursor.") unless id&.match?(/\A[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}\z/i)

          time = Time.iso8601(at)
          table = scope.arel_table
          scope = scope.where(table[column].lt(time).or(table[column].eq(time).and(table[:id].lt(id))))
        end
        rows = scope.order(column => :desc, :id => :desc).limit(51).to_a
        edge = rows[49] if rows.size > 50
        cursor = "#{edge[column].iso8601(6)}|#{edge.id}" if edge
        render json: extra.merge(data: rows.first(50).map(&), next_cursor: cursor)
      rescue ArgumentError
        render_error("Invalid cursor.")
      end
    end
  end
end
