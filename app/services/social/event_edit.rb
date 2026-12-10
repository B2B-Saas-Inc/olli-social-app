# frozen_string_literal: true

module Social
  # The rules for creating or changing a calendar event that publishes to a
  # social account, shared by CalendarEventsController and the avatar's calendar
  # tools. Who may touch the event at all is CalendarEventPolicy's business.
  class EventEdit
    BEING_PUBLISHED = "This post is being published. Wait a moment, then try again."

    # event is nil for a new one. changes are the incoming attributes.
    def initialize(workspace:, user:, event:, changes:)
      @workspace = workspace
      @user = user
      @event = event
      @changes = changes.to_h.to_hash.stringify_keys
    end

    # Why the change cannot be made, or nil.
    def problem
      account_id = @changes.key?("social_account_id") ? @changes["social_account_id"].presence : @event&.social_account_id

      return "That file is not in this workspace." if foreign_media_asset?
      return if account_id.blank? && !@event&.auto_publish?

      return BEING_PUBLISHED if @event&.status_processing? || @event&.status_publishing?

      changed = publishing_fields_changed?
      return "This post is already live. Its content, account and time cannot change." if @event&.status_published? && changed
      return unless changed
      if @event&.scheduled_engagements&.exists? && (account_id != @event.social_account_id || @user.id != @event.user_id)
        return "Only the creator can edit a post with engagements, and its publishing account cannot change."
      end

      account_problem(account_id) || schedule_problem(account_id)
    end

    # What to save on an existing event. The publisher owns the status of posts
    # that publish. A failed post that gets a new time or content goes back in
    # the queue.
    def attributes
      attributes = @changes.except("recurrence")
      will_publish = attributes.key?("social_account_id") ? attributes["social_account_id"].present? : @event.auto_publish?
      return attributes unless will_publish || @event.auto_publish?

      attributes.delete("status")
      attributes.delete("platform") if will_publish

      if @event.auto_publish? ? @event.status_failed? && time_changed? : will_publish
        attributes.merge!("status" => "scheduled", "publish_error" => nil)
      end
      attributes
    end

    private

    def foreign_media_asset?
      ids = [@changes["media_asset_id"].presence, *MediaList.asset_ids(Array(@changes["media_items"]).map do |item|
        item.to_h.stringify_keys
      end)].compact
      ids.any? && @workspace.assets.where(id: ids.uniq).count != ids.uniq.size
    end

    # Editing what goes out under an account needs the right to post as it,
    # both for whoever edits and for the creator the post is sent on behalf of.
    def account_problem(account_id)
      target = account_id && @workspace.social_accounts.find_by(id: account_id)
      return "That account is not available." if account_id && !target

      blocked = [@event&.social_account, target].compact.find { |account| !account.usable_by?(@user) }
      return "You cannot change posts for #{blocked.name}." if blocked
      return "The person who created this event cannot post as #{target.name}." if target && @event && !target.usable_by?(@event.user)

      CompanyPages.refusal(target) if newly_addressed?(target) && !CompanyPages.new(@workspace).destination?(target)
    end

    # An event keeps the account it already has, even after the workspace
    # changes its company page.
    def newly_addressed?(target)
      target.present? && target.id != @event&.social_account_id
    end

    def schedule_problem(account_id)
      return if account_id.blank?
      return unless @event.nil? || time_changed? || !@event.auto_publish?

      value = @changes["scheduled_for"].presence || @event&.scheduled_for
      time = value && Time.zone.parse(value.to_s)
      "Pick a time in the future." if time.nil? || time < 1.minute.ago
    rescue ArgumentError
      "That date and time is not valid."
    end

    def publishing_fields_changed?
      return true unless @event

      return true if (@event.platform == "youtube" || @changes.key?("youtube_options")) && @changes.slice("title", "youtube_options").any? do |k, v|
        v != @event.public_send(k)
      end

      thread_changed? || link_settings_changed? || media_items_changed? ||
        %w[content publishing_alt_text platform social_account_id media_asset_id].any? do |field|
          @changes.key?(field) && @changes[field].to_s != @event.public_send(field).to_s
        end || time_changed?
    end

    def media_items_changed?
      @changes.key?("media_items") && MediaList.normalize(Array(@changes["media_items"]).map do |item|
        item.to_h.stringify_keys
      end) != @event.media_items
    end

    def link_settings_changed?
      @changes.key?("link_settings") && ShortLinks::Plan.normalize(@changes["link_settings"]) != @event.link_settings
    end

    def thread_changed?
      @changes.key?("thread_replies") && Array(@changes["thread_replies"]) != @event.thread_replies
    end

    # Compared to the minute: date inputs drop seconds.
    def time_changed?
      value = @changes["scheduled_for"]
      return false if value.blank?

      time = Time.zone.parse(value.to_s)
      time.nil? || time.beginning_of_minute != @event.scheduled_for.beginning_of_minute
    rescue ArgumentError
      true
    end
  end
end
