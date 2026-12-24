# frozen_string_literal: true

module CommentCampaigns
  # Turns Meta notifications and polled comments into campaign contacts. The
  # words are matched here and dropped: only ids and names go further.
  class Intake
    OPT_OUT = /\A\W*(stop|unsubscribe)\W*\z/i

    def self.webhook(platform, entries)
      entries.each do |entry|
        next unless entry.is_a?(Hash) && entry["id"].is_a?(String)

        comments = Array(entry["changes"]).filter_map { |change| parse(platform, change, entry["time"]) }
        messages = Array(entry["messaging"]).select { |event| incoming?(event, entry["id"]) }
        next if comments.empty? && messages.empty?

        SocialAccount.status_active.where(platform: platform, external_id: entry["id"]).find_each do |account|
          intake = new(account)
          comments.each { |comment| intake.comment(comment) }
          messages.each { |event| intake.message(event.dig("sender", "id"), event["message"]) }
        end
      end
    end

    # A new top-level comment, or nil for anything else.
    def self.parse(platform, change, time)
      value = change.is_a?(Hash) ? change["value"] : nil
      return unless value.is_a?(Hash)

      from = value["from"].is_a?(Hash) ? value["from"] : {}
      if platform == "facebook"
        return unless change["field"] == "feed" && value["item"] == "comment" && value["verb"] == "add"
        return if value["parent_id"].present? && value["parent_id"] != value["post_id"]

        { id: value["comment_id"], post_ids: [value["post_id"]], author_id: from["id"], name: from["name"],
          text: value["message"], at: moment(value["created_time"]) }
      else
        return unless change["field"] == "comments" && value["parent_id"].blank?

        media = value["media"].is_a?(Hash) ? value["media"] : {}
        { id: value["id"], post_ids: media.values_at("id", "original_media_id").compact, author_id: from["id"],
          name: from["username"], text: value["text"], at: moment(time) }
      end
    end

    def self.incoming?(event, owner)
      event.is_a?(Hash) && event["message"].is_a?(Hash) && event.dig("message", "mid").is_a?(String) &&
        !event.dig("message", "is_echo") && event["recipient"].is_a?(Hash) && event.dig("recipient", "id") == owner &&
        event["sender"].is_a?(Hash) && event.dig("sender", "id").is_a?(String) && event.dig("sender", "id") != owner
    end

    # Meta sends Unix time in seconds or, in places, milliseconds.
    def self.moment(value)
      seconds = value.to_i
      return Time.current unless seconds.positive?

      Time.zone.at(seconds > 100_000_000_000 ? seconds / 1000 : seconds)
    end
    private_class_method :parse, :incoming?, :moment

    def initialize(account)
      @account = account
    end

    def comment(comment)
      return if comment[:id].blank? || own?(comment) || comment[:at] < 7.days.ago

      # A campaign for this one post goes before one for every post.
      campaign = campaigns.find do |row|
        comment[:at] >= row.enabled_at.change(usec: 0) && row.covers_post?(comment[:post_ids]) && row.matches?(comment[:text])
      end
      return unless campaign&.live?

      row = campaign.contacts.insert_all(
        [{ social_account_id: @account.id, comment_id: comment[:id], author_key: author_key(comment),
           name: comment[:name].to_s.truncate(120).presence, commented_at: comment[:at] }], returning: :id
      ).first
      # No row means this comment, or this person, is already in the campaign.
      CommentCampaignJob.perform_later(row["id"]) if row
    end

    def message(person_id, message)
      contact = CommentCampaignContact.waiting.where(social_account: @account, person_id: person_id).order(commented_at: :desc).first
      return unless contact

      if message["text"].to_s.match?(OPT_OUT)
        CommentCampaignContact.waiting.where(social_account: @account, person_id: person_id)
                              .update_all(status: "opted_out", replied_at: Time.current, updated_at: Time.current)
      else
        CommentCampaignJob.perform_later(contact.id, message["mid"])
      end
    end

    private

    def campaigns
      @campaigns ||= @account.workspace.comment_campaigns.enabled.where(social_account: @account)
                             .order(Arel.sql("post_external_id IS NULL"), :created_at).to_a
    end

    def own?(comment)
      comment[:author_id] == @account.external_id ||
        (@account.platform == "instagram" && @account.handle.present? && comment[:name].to_s.casecmp?(@account.handle))
    end

    # Polled Instagram comments carry only a username, so it is the key there.
    def author_key(comment)
      key = @account.platform == "instagram" ? comment[:name].to_s.downcase : comment[:author_id]
      key.presence || "comment:#{comment[:id]}"
    end
  end
end
