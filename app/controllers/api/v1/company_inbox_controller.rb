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

      # scope=mine lists the member's own profiles; otherwise the company accounts.
      def mailboxes
        mine = params[:scope] == "mine"
        admin = !mine && current_membership.role_admin?
        raise Pundit::NotAuthorizedError unless mine || admin || granted.exists?

        render json: { data: mine ? own_cards : company_cards(admin), admin: admin, members: admin ? active_members : [] }
      end

      def configure
        account = current_workspace.social_accounts.find(params[:id])
        personal = account.account_type != "organization"
        raise Pundit::NotAuthorizedError unless personal ? account.user_id == current_user.id : current_membership.role_admin?

        if request.delete?
          boxes.where(social_account_id: account.id).delete_all
          return head :no_content
        end
        raise Pundit::NotAuthorizedError unless CompanyMailbox.eligible?(account) && (personal || params[:confirm_company] == true)

        readers, responders = personal ? [[current_membership.id]] * 2 : params.values_at(:readers, :responders)
        return render_error("Invalid grants.") unless [readers, responders].all? { |a| a.is_a?(Array) && a.all?(String) }

        ids = current_workspace.workspace_memberships.active_members.where(id: readers).pluck(:id)
        unless readers.present? && (readers - ids).empty? && (responders - readers).empty?
          return render_error("Select active reviewers and give reply access only to reviewers.")
        end

        box = boxes.find_or_initialize_by(social_account: account)
        box.update!(external_id: account.external_id, platform: account.platform, readers: readers.uniq, responders: responders.uniq)
        CompanyInboxSyncJob.perform_later(box.id)
        head :no_content
      rescue ActiveRecord::RecordNotUnique
        render_error("This account is already assigned to a mailbox.", status: :conflict)
      end

      def conversations
        permitted = readable_boxes.select { |box| box.personal? == (params[:scope] == "mine") }
        permitted = permitted.select { |box| box.id == params[:mailbox_id] } if params[:mailbox_id].present?
        list = CompanyConversation.where(company_mailbox_id: permitted.map(&:id), last_activity_at: 7.days.ago..).includes(:company_mailbox)
        list = list.joins(:company_mailbox).where(company_mailboxes: { platform: params[:platform] }) if params[:platform].present?
        list = list.where(kind: params[:kind]) if CompanyMailbox::CHANNELS.key?(params[:kind])
        if params[:unread] == "true"
          list = list.where("last_inbound_at > COALESCE((read_through ->> ?)::timestamp, '-infinity'::timestamp)", current_membership.id)
        end
        page(list, :last_activity_at) { |row| row.summary(current_membership, preview: true) }
      end

      def messages
        row = conversation
        page(row.company_messages.where(occurred_at: 7.days.ago..), :occurred_at, conversation: row.summary(current_membership)) do |msg|
          { id: msg.id, text: msg.body, direction: msg.direction, at: msg.occurred_at, outcome: msg.outcome, sender: msg.sender,
            avatar: msg.avatar }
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

      def company_cards(admin)
        selected = Social::CompanyPages.new(current_workspace).chosen
        CompanyMailbox::PLATFORMS.flat_map do |platform|
          accounts = current_workspace.social_accounts.where(platform: platform, account_type: "organization", external_id: selected[platform])
          accounts = accounts.where(id: granted.select(:social_account_id)) unless admin
          cards = accounts.map { |account| card(account, admin) }
          cards.empty? ? [{ platform: platform, state: "missing", status: unavailable(platform), notes: [] }] : cards
        end
      end

      # A member's own profiles, on the networks that have an API for one.
      def own_cards
        current_workspace.social_accounts.status_active
                         .where(user: current_user, account_type: "personal", platform: CompanyMailbox::PERSONAL)
                         .order(:platform, :name).map { |account| card(account, true) }
      end

      def unavailable(platform)
        return "No company Page chosen. LinkedIn shares comments on Page posts, not Page messages." if platform == "linkedin"

        "No company account chosen. Connect it in Settings > Integrations and mark it as the company account."
      end

      # What the account is doing now, or the one thing that has to happen next.
      def progress(account, box, manage)
        return ["reconnect", "Reconnect this account in Settings > Integrations."] unless account.connected?

        if box&.enabled?
          return ["delayed", "Sync delayed"] if box.retry_at || (box.last_sync_at && box.last_sync_at < 30.minutes.ago)

          return box.last_sync_at ? %w[on Receiving] : ["on", "Initial sync pending"]
        end
        if CompanyMailbox.eligible?(account)
          return ["ready", "Ready. Turn it on to start syncing."] if account.account_type != "organization"

          return ["ready", manage ? "Ready. Choose who can review it, then save." : "Waiting for an admin to choose reviewers."]
        end

        ["blocked", blocker(account)]
      end

      # Why an account can't be turned on. Permission gaps come first only when
      # they are the reason: a Bluesky account reads comments with no extra
      # permission, so its blocker is the connection itself.
      def blocker(account)
        wanted = CompanyMailbox.requested(account)
        readable = CompanyMailbox.channels(account)
        # Private messages open network by network, once the network approves Olli for them.
        name = network(account)
        return "Olli can't read #{name} private messages yet. They open up once #{name} approves Olli for them." if wanted.empty? && readable.empty?
        return "The member who connected this account no longer has access. Connect it again from an active member." if account.user.disabled_at

        if readable.empty?
          return "#{account.user.display_name.presence || "The account owner"} needs to authorize inbox access." if account.user_id != current_user.id
          return "Needs your permission to read this inbox. Authorize it below." if reauthorizable?(account)

          missing = wanted - account.integration.scopes.to_a
          return "Needs inbox permission (#{missing.join(", ")}). Reconnect this account in Settings > Integrations."
        end

        "Reconnect this account in Settings > Integrations: the connection no longer matches it."
      end

      def notes(account, box)
        list = []
        channels = CompanyMailbox.channels(account)
        if CompanyMailbox::CHANNELS.dig("messages", account.platform) && channels == ["comments"]
          list << if CompanyMailbox.approved?(account, "read")
                    "Private messages need one more permission."
                  else
                    "Comments only. Olli can't read #{network(account)} private messages yet."
                  end
        end
        list << "Page messages stay on LinkedIn: it shares them only with approved partners." if account.platform == "linkedin"
        list << "Review only. Replying needs one more permission." if box&.enabled? && channels.any? && channels.none? { |c| box.writable?(c) }
        list
      end

      def network(account)
        Social::PostRules::NAMES.fetch(account.platform, account.platform.to_s.titleize)
      end

      def reauthorizable?(account)
        %w[threads youtube bluesky].include?(account.platform)
      end

      def card(account, manage)
        box = boxes.find_by(social_account: account)
        state, status = progress(account, box, manage)
        personal = account.account_type != "organization"
        result = { id: box&.id, account_id: account.id, name: account.name, avatar: account.picture_url,
                   platform: account.platform, personal: personal,
                   state: state, status: status, notes: notes(account, box), channels: CompanyMailbox.channels(account),
                   last_sync_at: box&.last_sync_at }
        if manage
          if account.platform == "linkedin" && !personal && account.external_id.match?(/\A\d+\z/)
            result[:page_url] = "https://www.linkedin.com/company/#{account.external_id}/"
          end
          mine = account.user_id == current_user.id
          result[:reconnect] = mine && reauthorizable?(account) && (CompanyMailbox.requested(account) - account.integration.scopes.to_a).any?
          result[:x_reconnect] = account.platform == "twitter" && mine &&
                                 CompanyMailbox.approved?(account, "read") &&
                                 (account.integration.scopes.to_a.exclude?("dm.read") ||
                                  (CompanyMailbox.approved?(account, "write") && account.integration.scopes.to_a.exclude?("dm.write")))
          result.merge!(configurable: CompanyMailbox.eligible?(account).present?, readers: box&.readers || [], responders: box&.responders || [])
        end
        result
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
