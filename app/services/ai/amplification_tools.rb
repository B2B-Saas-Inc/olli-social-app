# frozen_string_literal: true

module Ai
  # The avatar's amplification tools, shared by AvatarToolRegistry and
  # AvatarTools. They hold to what the REST endpoints apply: the amplify module
  # flag, AmplificationPostPolicy and AmplificationService.
  class AmplificationTools
    DEFAULT_LIMIT = 20
    MAX_LIMIT = 100

    # Submitting reaches the whole workspace and cannot be taken back. Nothing
    # enforces the confirmation: it is an instruction to the model.
    CREATE_DESCRIPTION = "Add a published post from the calendar to the amplification queue for team " \
                         "members to like, comment on and reshare. This immediately notifies every other " \
                         "active workspace member (in the app, by email and by Slack, as their preferences " \
                         "allow) and emails the user a confirmation. Confirm with the user before calling " \
                         "this: show them the post and the preview teammates will see."

    CREATE_REFUSED = "Submitting posts for amplification needs a workspace membership and an active subscription."

    EVENT_PARAMETER = "UUID of the published calendar event to amplify"
    PREVIEW_PARAMETER = "The note teammates see, such as what to say when they amplify. " \
                        "Defaults to the start of the post."
    AUDIENCE_PARAMETER = "Who the post is meant to reach"
    URL_PARAMETER = "Public URL of the live post. Defaults to the one recorded when it was published."

    def initialize(workspace:, user:)
      @workspace = workspace
      @user = user
    end

    # input: optionally :platform, :user_id and :limit.
    def list(input)
      refusal = refusal_for(:index?, queue_entry)
      return refusal if refusal

      posts = filtered(input[:platform], input[:user_id])

      {
        amplification_posts: posts.recent.limit(limit(input[:limit]))
                                  .includes(:submitted_by, :amplification_participants)
                                  .map { |post| summary(post) },
        total: posts.count
      }
    end

    # input: :calendar_event_id, and optionally :content_preview,
    # :target_audience and :post_url.
    def create(input)
      refusal = refusal_for(:create?, queue_entry)
      return refusal if refusal

      event = @workspace.calendar_events.find_by(id: input[:calendar_event_id])
      return failure("Calendar event not found with ID: #{input[:calendar_event_id]}") unless event

      post_id = network_post_id(event)
      return failure("This event has not been published to a social network, so there is no post to amplify.") unless post_id

      submit(post_attributes(event, post_id, input))
    end

    # input: :amplification_post_id.
    def join(input)
      refusal = refusal_for(:index?, queue_entry)
      return refusal if refusal

      post = @workspace.amplification_posts.find_by(id: input[:amplification_post_id])
      return failure("Amplification post not found with ID: #{input[:amplification_post_id]}") unless post

      refusal = refusal_for(:show?, post)
      return refusal if refusal

      result = AmplificationService.new(@user, @workspace).join_amplification(post)
      return failure(result[:error]) unless result[:success]

      capture("amplification_joined", amplification_post_id: post.id)

      {
        success: true,
        message: "Joined amplification for '#{post.content_preview&.truncate(50)}'",
        participants_count: post.participant_count
      }
    end

    private

    # Why the tool is closed to the user, or nil.
    def refusal_for(query, record)
      return failure("This feature is not enabled for this workspace.") unless module_on?

      return if AmplificationPostPolicy.new(@user, record).public_send(query)

      failure(query == :create? ? CREATE_REFUSED : "You do not have permission to do this.")
    end

    # The same flags the REST endpoints go by.
    def module_on?
      FeatureFlagService.flags_for(workspace: @workspace, user: @user)["amplify"] == true
    end

    # An unsaved post stands in for the queue as a whole, as in the controller.
    def queue_entry
      AmplificationPost.new(workspace: @workspace)
    end

    # The post's ID on its network, which is what the web app submits as
    # original_post_id. Events published before external_post_id only have the
    # LinkedIn one.
    def network_post_id(event)
      return unless event.status_published?

      event.external_post_id.presence || event.linkedin_post_id.presence
    end

    def post_attributes(event, post_id, input)
      {
        original_post_id: post_id,
        platform: event.platform.presence || ("linkedin" if event.linkedin_post_id.present?),
        content_preview: input[:content_preview].presence || event.content&.truncate(200),
        target_audience: input[:target_audience].presence,
        post_url: input[:post_url].presence || event.external_post_url
      }
    end

    # Saves the post, notifies the workspace and emails the user.
    def submit(attributes)
      result = AmplificationService.new(@user, @workspace).submit_for_amplification(attributes)
      return { success: false, errors: result[:details].presence || [result[:error]] } unless result[:success]

      post = result[:post]
      capture("amplification_submitted", platform: post.platform, amplification_post_id: post.id)

      {
        success: true,
        amplification_post: post.slice(:id, :platform, :original_post_id, :content_preview, :post_url).symbolize_keys,
        message: "Added to the amplification queue. Teammates are being notified."
      }
    end

    def filtered(platform, user_id)
      posts = @workspace.amplification_posts
      posts = posts.by_platform(platform) if platform.present?
      return posts if user_id.blank?

      # Text that is not an ID would be read as NULL, which matches the posts of deleted authors.
      id = AmplificationPost.type_for_attribute(:submitted_by_id).cast(user_id)
      id ? posts.submitted_by_user(id) : posts.none
    end

    def limit(value)
      value.present? ? value.to_i.clamp(1, MAX_LIMIT) : DEFAULT_LIMIT
    end

    def summary(post)
      author = post.submitted_by

      {
        id: post.id,
        content_preview: post.content_preview&.truncate(200),
        platform: post.platform,
        target_audience: post.target_audience,
        post_url: post.post_url,
        submitted_by: author && (author.display_name || author.email),
        participants_count: post.amplification_participants.size,
        current_user_participated: post.amplification_participants.any? { |p| p.user_id == @user.id },
        created_at: post.created_at
      }
    end

    def capture(event, properties)
      PosthogService.capture(distinct_id: @user.id, event: event,
                             properties: { workspace_id: @workspace.id }.merge(properties))
    end

    def failure(message)
      { success: false, errors: [message] }
    end
  end
end
