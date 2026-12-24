# frozen_string_literal: true

module CommentCampaigns
  # Every change to a comment campaign, for the REST controller and the in-app
  # agent alike. Permission checks are the caller's, through CommentCampaignPolicy.
  class Editor
    class NotReady < StandardError
      attr_reader :problems

      def initialize(problems)
        @problems = problems
        super(problems.first)
      end
    end

    # Meta would not turn on the account's notifications.
    class Refused < StandardError; end

    def initialize(workspace:, user:)
      @workspace = workspace
      @user = user
    end

    # The accounts this person may post as.
    def accounts
      ::SocialAccount.destinations_for(@user, @workspace).where(platform: CommentCampaign::PLATFORMS)
    end

    # False when it is not valid. Raises RecordNotFound for an account the person may not use.
    def save(campaign, attributes)
      campaign.assign_attributes(attributes)
      accounts.find(campaign.social_account_id) if campaign.social_account_id_changed? && campaign.social_account_id
      # Another account needs its own notifications, which turning on sets up.
      campaign.enabled = false if campaign.persisted? && (campaign.social_account_id_changed? || campaign.problems.any?)
      campaign.save
    end

    def enable!(campaign)
      problems = campaign.problems
      raise NotReady, problems if problems.any?

      Client.new(campaign.social_account).subscribe!
      campaign.update!(enabled: true, enabled_at: Time.current) unless campaign.enabled?
    rescue Faraday::Error, JSON::ParserError, KeyError, ::Social::PublishError => e
      raise Refused, "Could not turn on comment notifications. #{::Social::ErrorMessage.from(e)}"
    end

    # The account's recent posts, to choose one from.
    def posts(account_id)
      Client.new(accounts.find(account_id)).posts
    rescue Faraday::Error, JSON::ParserError, KeyError, ::Social::PublishError => e
      raise Refused, "Could not read the account's posts. #{::Social::ErrorMessage.from(e)}"
    end
  end
end
