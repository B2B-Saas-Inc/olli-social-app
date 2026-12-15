# frozen_string_literal: true

module Ai
  # The avatar's Feed tools (spec 13.3). They apply what the REST endpoints
  # apply: the feed module flag, FeedItemPolicy and Feed::Items. Approving,
  # dismissing, pinning and clipping run directly and report what they did.
  class FeedTools
    LIST_DESCRIPTION = "List the workspace's Feed: links and posts the team is cleared to share, pinned first, " \
                       "then newest. Filter by source: team (company and member posts), rss or clip."
    APPROVALS_DESCRIPTION = "List items waiting for approval before they join the Feed. Admins see every waiting " \
                            "item; members see only the links they clipped themselves."
    PREVIEW_DESCRIPTION = "Read a web page's title, site, description and picture without saving anything, and " \
                          "say whether the link is already in the Feed."
    CLIP_DESCRIPTION = "Clip a link to the Feed, with an optional quote (up to 500 characters) and note (up to " \
                       "140). An admin's clip is approved at once; anyone else's waits for an admin. A link already " \
                       "approved is refused and the existing item named."
    APPROVE_DESCRIPTION = "Approve a waiting Feed item so the whole team can share it (admins only). Tells the " \
                          "person who clipped it."
    DISMISS_DESCRIPTION = "Dismiss a Feed item (admins, or the person who clipped it while it waits). It can be " \
                          "restored in the app for 30 days, then it is deleted."
    PIN_DESCRIPTION = "Pin an approved Feed item to the top of the Feed, or unpin it with pinned: false " \
                      "(admins only)."
    GET_DESCRIPTION = "Read one Feed item: its link or post, quote, note, who clipped it and its status."
    RESTORE_DESCRIPTION = "Bring back a dismissed Feed item within 30 days of dismissal, as approved (admins only). " \
                          "Refused if the same link is already back in the Feed."
    UPDATE_SETTINGS_DESCRIPTION = "Change the Feed's approval settings (admins only). Give only the settings to " \
                                  "change: approve_company_posts, hold_member_posts, hold_rss_items (true or false)."
    SETTINGS_DESCRIPTION = "Read the Feed's approval settings: approve_company_posts (company page posts join " \
                           "at once), hold_member_posts (members' own posts wait for an admin) and hold_rss_items " \
                           "(RSS items wait for an admin)."

    DEFAULT_LIMIT = 20
    MAX_LIMIT = 100

    def initialize(workspace:, user:)
      @workspace = workspace
      @user = user
    end

    def list(input)
      gate(:index?) || page(@workspace.feed_items.approved.from_source(input[:source])
                                       .order(Arel.sql("feed_items.pinned_at DESC NULLS LAST")), input)
    end

    def approvals(input)
      return gate(:index?) if gate(:index?)

      scope = @workspace.feed_items.pending
      scope = scope.where(submitted_by_id: @user.id) unless admin?
      page(scope, input)
    end

    def preview(input)
      return gate(:preview?) if gate(:preview?)

      result = service.preview(input[:url])
      preview = result[:preview]
      existing = result[:existing]
      preview.to_h.compact.merge(already_in_feed: existing.present?, existing_item_id: existing&.id,
                                 existing_status: existing&.status)
    rescue ::Feed::Items::Invalid => e
      failure(e.message)
    end

    def clip(input)
      return gate(:create?) if gate(:create?)

      item = service.clip!(url: input[:url], quote: input[:quote], note: input[:note], origin: "app")
      capture("feed_item_clipped", origin: "avatar", auto_approved: item.approved?, has_quote: input[:quote].present?,
                                   has_note: input[:note].present?, has_image: item.image_source_url.present?)
      done(item, item.approved? ? "Clipped and approved: it is in the Feed now." : "Clipped. It waits for an admin to approve it.")
    rescue ::Feed::Items::Duplicate => e
      failure(e.message, code: "duplicate", existing_item_id: e.item.id, existing_status: e.item.status)
    rescue ::Feed::Items::Invalid => e
      failure(e.message)
    end

    def show(input)
      act(input, :show?) { |item| { success: true, feed_item: summary(item) } }
    end

    def approve(input)
      act(input, :approve?) do |item|
        waiting = item.minutes_waiting
        service.approve!(item)
        capture("feed_item_approved", source_type: item.source_type, minutes_waiting: waiting)
        done(item, "Approved. It is in the Feed now.")
      end
    end

    def dismiss(input)
      act(input, :dismiss?) do |item|
        waiting = item.minutes_waiting
        service.dismiss!(item)
        capture("feed_item_dismissed", source_type: item.source_type, minutes_waiting: waiting)
        done(item, "Dismissed. It can be restored in the app for 30 days.")
      end
    end

    def restore(input)
      act(input, :restore?) do |item|
        service.restore!(item)
        done(item, "Restored. It is back in the Feed.")
      rescue ::Feed::Items::Duplicate => e
        failure(e.message, code: "duplicate", existing_item_id: e.item.id, existing_status: e.item.status)
      rescue ::Feed::Items::Invalid => e
        failure(e.message)
      end
    end

    def pin(input)
      unpin = input[:pinned] == false || input[:pinned].to_s == "false"
      act(input, unpin ? :unpin? : :pin?) do |item|
        unpin ? service.unpin!(item) : service.pin!(item)
        done(item, unpin ? "Unpinned." : "Pinned to the top of the Feed.")
      rescue ::Feed::Items::Invalid => e
        failure(e.message)
      end
    end

    def settings(_input = {})
      gate(:settings?) || ::Feed::Settings.new(@workspace).to_h.symbolize_keys
    end

    def update_settings(input)
      return gate(:update_settings?) if gate(:update_settings?)

      changes = input.to_h.stringify_keys.slice(*::Feed::Settings::KEYS.keys)
      return failure("Give at least one setting to change: #{::Feed::Settings::KEYS.keys.join(", ")}.") if changes.empty?

      { success: true, message: "Feed settings saved.", settings: ::Feed::Settings.new(@workspace).update!(changes).symbolize_keys }
    end

    private

    def service
      ::Feed::Items.new(workspace: @workspace, user: @user)
    end

    def blank_item = FeedItem.new(workspace: @workspace)

    def admin?
      FeedItemPolicy.new(@user, blank_item).approve?
    end

    # The module and policy refusals the endpoints give, or nil.
    def gate(action, record = blank_item)
      FeatureGate.new(workspace: @workspace, user: @user).module_refusal(:feed) ||
        (failure(refusal_message(action)) unless FeedItemPolicy.new(@user, record).public_send(action))
    end

    def act(input, action)
      item = @workspace.feed_items.find_by(id: input[:feed_item_id])
      return gate(:index?) || failure("Feed item not found with ID: #{input[:feed_item_id]}") unless item

      refusal = gate(action, item)
      return refusal if refusal

      yield item
    end

    def refusal_message(action)
      case action
      when :approve?, :restore?, :pin?, :unpin?, :update_settings? then "Only a workspace admin can do that in the Feed."
      when :dismiss? then "Only an admin, or the person who clipped it while it waits, can dismiss this item."
      else "You need to be a member of this workspace to use the Feed."
      end
    end

    def page(scope, input)
      limit = input[:limit].to_i.clamp(1, MAX_LIMIT)
      limit = DEFAULT_LIMIT if input[:limit].blank?
      { feed_items: scope.newest_first.limit(limit).includes(:submitted_by).map { |item| summary(item) }, total: scope.count }
    end

    def summary(item)
      {
        id: item.id, source_type: item.source_type, status: item.status, url: item.url, title: item.title,
        site_name: item.site_name, description: item.description&.truncate(280), body_text: item.body_text&.truncate(500),
        quote: item.quote, note: item.note, pinned: item.pinned?, has_image: item.image.attached?,
        submitted_by: item.submitted_by&.then { |u| u.display_name.presence || u.full_name },
        created_at: item.created_at.iso8601, extra_clips: Array(item.additional_clips).size
      }.compact
    end

    def done(item, message)
      { success: true, message: message, feed_item: summary(item.reload) }
    end

    def failure(message, **extra)
      { success: false, error: message, **extra }
    end

    def capture(event, **properties)
      ProductEvent.capture(event, user: @user, workspace: @workspace, properties: properties)
    end
  end
end
