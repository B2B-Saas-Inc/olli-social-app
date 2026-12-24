# frozen_string_literal: true

module CommentCampaigns
  # Sends one person the next message of their campaign. Each send is claimed
  # and saved first, so a crash or an unclear answer never sends it twice.
  class Messenger
    class RateLimited < StandardError; end

    RATE_CODES = [4, 17, 32, 613].freeze

    def initialize(contact)
      @contact = contact
      @campaign = contact.comment_campaign
    end

    # The one private reply Meta allows for a comment.
    def start
      return fail!("The campaign was off or not ready when this comment arrived.") unless ready? || !pending?
      return unless @contact.claim!("pending")

      sending("pending") do
        person = client.private_reply(@contact.comment_id, @campaign.first_message)
        if @campaign.waits_for_reply?
          next fail!("Meta did not say who received the first message, so replies cannot be matched.") if person.blank?

          @contact.update!(person_id: person, status: "awaiting_reply")
        else
          delivered!(person_id: person)
        end
      end
      reply_in_public if %w[awaiting_reply delivered].include?(@contact.status)
    end

    # The person wrote back, which opens Meta's 24-hour window to message them.
    def answer(message_id)
      return unless ready? && @contact.last_message_id != message_id

      stage = @contact.status
      return unless CommentCampaignContact::WAITING.include?(stage)
      return unless @contact.claim!(stage, last_message_id: message_id, replied_at: @contact.replied_at || Time.current)

      sending(stage) do
        followed = follow_status
        if followed == false && stage == "awaiting_reply"
          client.message(@contact.person_id, @campaign.follow_message)
          @contact.update!(status: "awaiting_follow", followed: false)
        else
          client.message(@contact.person_id, @campaign.delivery_message)
          delivered!(followed: followed)
        end
      end
    end

    private

    def pending? = @contact.status == "pending"
    def ready? = @contact.social_account_id == @campaign.social_account_id && @campaign.live?
    def client = @client ||= Client.new(@contact.social_account)

    # A failed lookup is recorded as unknown and never keeps the link back.
    def follow_status
      client.follow_status(@contact.person_id) if @campaign.checks_follow?
    rescue Faraday::Error, JSON::ParserError => e
      raise if rate_limited?(e)

      nil
    end

    def sending(stage)
      yield
    rescue Faraday::Error => e
      if rate_limited?(e)
        @contact.update!(status: stage, last_message_id: nil)
        raise RateLimited, "Meta is limiting messages for this account."
      end
      # A 4xx is a refusal. Anything else may have reached the person.
      refused = e.response_status.to_i.between?(400, 499)
      fail!(refused ? Social::ErrorMessage.from(e) : CommentCampaignContact::UNCERTAIN)
    rescue JSON::ParserError
      fail!(CommentCampaignContact::UNCERTAIN)
    rescue Social::PublishError, ArgumentError => e
      fail!(e.message)
    end

    def rate_limited?(error)
      return false unless error.is_a?(Faraday::Error)
      return true if error.response_status == 429

      body = error.response_body
      body = JSON.parse(body) if body.is_a?(String)
      body.is_a?(Hash) && RATE_CODES.include?(body.dig("error", "code"))
    rescue JSON::ParserError
      false
    end

    def delivered!(**changes) = @contact.update!(status: "delivered", delivered_at: Time.current, **changes)

    def fail!(reason)
      @contact.update!(status: "failed", error: reason.to_s.truncate(250))
    end

    # A courtesy under the comment, worded differently from one person to the next.
    # The message has gone, so a refusal is only reported.
    def reply_in_public
      text = Spintax.spin(@campaign.public_reply)
      client.public_reply(@contact.comment_id, text) if text.present?
    rescue Faraday::Error, JSON::ParserError => e
      Rails.logger.warn("[CommentCampaigns] Public reply failed for contact #{@contact.id}: #{e.class}")
    end
  end
end
