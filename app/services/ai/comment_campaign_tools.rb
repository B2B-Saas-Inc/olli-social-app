# frozen_string_literal: true

module Ai
  # The avatar's Comment to DM tools. They apply what the REST endpoints apply:
  # the comment_campaigns module flag, CommentCampaignPolicy and
  # CommentCampaigns::Editor. Turning one on sends private messages to the
  # public, so it is two-turn (13.2 rule 4): the messages are shown under the
  # reply and it happens only when the user's next message confirms it. For the
  # same reason a change to a campaign that is on turns it off.
  class CommentCampaignTools
    KIND = "comment_campaign_enable"

    LIST_DESCRIPTION = "List the workspace's Comment to DM campaigns: someone comments a keyword on a Facebook Page " \
                       "or Instagram post and gets a private message with a link. Each has its messages, whether it is " \
                       "on, what stops it being turned on (problems) and how many people got the link. Pass " \
                       "campaign_id to read one."
    CREATE_DESCRIPTION = "Create a Comment to DM campaign (admins only). It is created off; use enable_comment_campaign " \
                         "to turn it on. Olli can check three things about a person: their comment, their reply and, on " \
                         "Instagram only, whether they follow. Likes, shares and sends to a friend can be asked for but " \
                         "never checked, and the link is never held back for any of them."
    UPDATE_DESCRIPTION = "Change a Comment to DM campaign (admins only). Give only what changes. A campaign that is on " \
                         "is turned off, so the user sees the new messages before anyone gets them."
    ENABLE_DESCRIPTION = "Turn a Comment to DM campaign on (admins only). Nothing changes yet: its messages are shown " \
                         "to the user, who must reply \"confirm\"; then call confirm_publish."
    DISABLE_DESCRIPTION = "Turn a Comment to DM campaign off (admins only). It takes effect at once, and people still " \
                          "waiting do not get the link while it is off."
    PEOPLE_DESCRIPTION = "List the people in a Comment to DM campaign, newest first: when they commented, whether they " \
                         "replied and follow, and whether they got the link."
    POSTS_DESCRIPTION = "List a Facebook Page's or Instagram account's recent posts (admins only), to choose the one a " \
                        "Comment to DM campaign covers."

    MAX_PEOPLE = 50
    WRITABLE = %w[name social_account_id post_external_id post_title post_url match_mode wait_for_reply opening_message
                  follow_message message public_reply link_url keywords asks].freeze

    def initialize(workspace:, user:, pending: nil)
      @workspace = workspace
      @user = user
      @pending = pending
    end

    def list(input)
      return gate(:index?) if gate(:index?)
      return act(input, :show?) { |campaign| { success: true, campaign: summary(campaign) } } if input[:campaign_id].present?

      campaigns = @workspace.comment_campaigns.includes(social_account: :integration).order(created_at: :desc).to_a
      { campaigns: campaigns.map { |campaign| summary(campaign) }, enabled: campaigns.count(&:enabled?), total: campaigns.size }
    end

    def create(input)
      campaign = @workspace.comment_campaigns.build(created_by: @user)
      refusal = gate(:create?, campaign)
      return refusal if refusal

      save(campaign, input) do
        problems = campaign.problems
        "Created, and off. #{problems.any? ? "Before it can be turned on: #{problems.join(" ")}" : "It is ready to turn on."}"
      end
    end

    def update(input)
      act(input, :update?) do |campaign|
        was_on = campaign.enabled?
        campaign.enabled = false
        save(campaign, input) do
          was_on ? "Saved, and turned off. Use enable_comment_campaign to show the user the new messages and turn it back on." : "Saved."
        end
      end
    end

    # Prepares turning it on; confirm_publish carries it out.
    def enable(input)
      act(input, :enable?) do |campaign|
        next failure("It is already on.") if campaign.enabled?

        problems = campaign.problems
        next failure("It cannot be turned on yet: #{problems.join(" ")}", problems: problems) if problems.any?
        next failure(SocialPublishing::NEEDS_CONVERSATION) unless @pending

        @pending.add("kind" => KIND, "campaign_id" => campaign.id, "updated_at" => campaign.updated_at.iso8601(6))
        { success: true, saved: false, confirmation_required: true, campaign: summary(campaign),
          message: "Nothing has changed yet. The campaign's messages are shown to the user under your reply. Ask them " \
                   "to reply \"confirm\" to turn it on, and end your turn." }
      end
    end

    # Turns on a campaign the user has just confirmed, unless it changed since.
    def carry_out_enable(post)
      campaign = @workspace.comment_campaigns.find_by(id: post["campaign_id"])
      return failure("That campaign was deleted.") unless campaign

      refusal = gate(:enable?, campaign)
      return refusal if refusal
      if campaign.updated_at.iso8601(6) != post["updated_at"]
        return failure("That campaign changed after you saw it, so it was not turned on. Prepare it again.")
      end

      editor.enable!(campaign)
      { success: true, message: "Turned on: #{campaign.name}.", campaign: summary(campaign) }
    rescue CommentCampaigns::Editor::NotReady => e
      failure("It cannot be turned on: #{e.problems.join(" ")}")
    rescue CommentCampaigns::Editor::Refused => e
      failure(e.message)
    end

    def disable(input)
      act(input, :disable?) do |campaign|
        campaign.update!(enabled: false)
        { success: true, message: "Turned off.", campaign: summary(campaign) }
      end
    end

    def people(input)
      act(input, :contacts?) do |campaign|
        limit = input[:limit].present? ? input[:limit].to_i.clamp(1, MAX_PEOPLE) : 20
        people = campaign.contacts.newest_first.limit(limit).map do |person|
          { name: person.name, status: person.status, follows: person.followed, commented_at: person.commented_at&.iso8601,
            replied_at: person.replied_at&.iso8601, got_link_at: person.delivered_at&.iso8601, error: person.error }.compact
        end
        { people: people, total: campaign.contacts.count }
      end
    end

    def posts(input)
      gate(:posts?) || { posts: editor.posts(input[:social_account_id]) }
    rescue ActiveRecord::RecordNotFound
      failure(NO_ACCOUNT)
    rescue CommentCampaigns::Editor::Refused => e
      failure(e.message)
    end

    NO_ACCOUNT = "No connected Facebook Page or Instagram account of yours has that id."

    # What the person sees before confirming: who gets messaged, and every message.
    def self.preview(workspace, post)
      campaign = workspace.comment_campaigns.find_by(id: post["campaign_id"])
      return "**Turn on a Comment to DM campaign** (it was deleted)" unless campaign

      words = campaign.keywords.map { |word| "“#{word}”" }.to_sentence(two_words_connector: " or ", last_word_connector: " or ")
      where = campaign.post_external_id ? "the post “#{campaign.post_title || campaign.post_url || campaign.post_external_id}”" : "any post"
      said = campaign.match_mode == "exact" ? "only #{words}" : words
      [
        "**Turn on Comment to DM: #{campaign.name}**",
        "When someone comments #{said} on #{where} of #{campaign.social_account&.name} (#{campaign.platform&.capitalize}), " \
        "Olli sends them a private message.",
        *messages(campaign).flat_map { |label, text| ["**#{label}**", quote(text)] }
      ].join("\n\n")
    end

    def self.messages(campaign)
      public_reply = ["Public reply, one wording per comment", campaign.public_reply] if campaign.public_reply
      return [["Private message", campaign.first_message], public_reply].compact unless campaign.waits_for_reply?

      [["First private message", campaign.first_message],
       (["If they do not follow yet", campaign.follow_message] if campaign.checks_follow?),
       ["Once they reply", campaign.delivery_message], public_reply].compact
    end

    def self.quote(text) = text.to_s.lines.map { |line| "> #{line.chomp}" }.join("\n")
    private_class_method :messages, :quote

    private

    def editor = CommentCampaigns::Editor.new(workspace: @workspace, user: @user)

    def save(campaign, input)
      attributes = input.to_h.stringify_keys.slice(*WRITABLE)
      return failure(campaign.errors.full_messages.to_sentence) unless editor.save(campaign, attributes)

      { success: true, message: yield, campaign: summary(campaign) }
    rescue ActiveRecord::RecordNotFound
      failure(NO_ACCOUNT)
    end

    def summary(campaign)
      by_status = campaign.contacts.group(:status).count
      {
        id: campaign.id, name: campaign.name, enabled: campaign.enabled?, platform: campaign.platform,
        account: campaign.social_account&.name, **campaign.attributes.slice(*WRITABLE).symbolize_keys.except(:name),
        commented: by_status.values.sum, got_link: by_status.fetch("delivered", 0), problems: campaign.problems
      }.compact
    end

    def gate(action, record = CommentCampaign.new(workspace: @workspace))
      FeatureGate.new(workspace: @workspace, user: @user).module_refusal(:comment_campaigns) ||
        (failure(refusal_message(action)) unless CommentCampaignPolicy.new(@user, record).public_send(action))
    end

    def act(input, action)
      campaign = @workspace.comment_campaigns.find_by(id: input[:campaign_id])
      return gate(:index?) || failure("Campaign not found with ID: #{input[:campaign_id]}") unless campaign

      gate(action, campaign) || yield(campaign)
    end

    def refusal_message(action)
      if %i[index? show? contacts?].include?(action)
        "You need to be a member of this workspace to see Comment to DM campaigns."
      else
        "Only a workspace admin can create, change or turn on Comment to DM campaigns."
      end
    end

    def failure(message, **extra)
      { success: false, error: message, **extra }
    end
  end
end
