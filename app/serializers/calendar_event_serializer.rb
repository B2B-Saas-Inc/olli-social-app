class CalendarEventSerializer
  include JSONAPI::Serializer

  attributes :title, :content, :platform, :scheduled_for,
             :status, :created_at, :updated_at

  attributes :recurrence_series_id, :occurrence_index

  attributes :social_account_id, :media_asset_id, :external_post_url, :publish_error, :published_at

  # The post's files in order: [{ asset_id:, alt_text: }]. media_asset_id is the first.
  attribute :media_items do |event|
    event.media_items.presence || (event.media_asset_id ? [{ "asset_id" => event.media_asset_id }] : [])
  end

  attribute :engagements do |event|
    event.scheduled_engagements.map { |a| a.slice(:id, :actor_name, :kind, :delay_minutes, :status) }
  end

  attributes :thread_replies, :publishing_alt_text, :youtube_options, :link_settings

  attribute :youtube_delivery do |event|
    event.publishing_state.slice("actual_visibility", "thumbnail", "processing") if event.platform == "youtube"
  end

  # How many posts of an X thread X has accepted.
  attribute :thread_posted_count do |event|
    event.thread_post_ids.size
  end

  attribute :auto_publish, &:auto_publish?
  # Made on the network, outside Olli, and imported for its numbers.
  attribute :imported, &:imported?

  attribute :social_account do |event|
    account = event.social_account
    next unless account

    { id: account.id, platform: account.platform, account_type: account.account_type,
      name: account.name, handle: account.handle, avatar_url: account.picture_url, owner_id: account.user_id }
  end

  attribute :recurrence do |event|
    next nil unless event.recurrence_series

    {
      frequency: event.recurrence_series.frequency,
      interval: event.recurrence_series.interval,
      end_type: event.recurrence_series.end_type,
      occurrences: event.recurrence_series.occurrences,
      ends_on: event.recurrence_series.ends_on&.iso8601
    }
  end

  # Inline user attributes so the frontend unwrapResource helper can access them
  attribute :creator do |event|
    next unless event.user

    { id: event.user.id, email: event.user.email, display_name: event.user.display_name, photo_url: event.user.photo_url }
  end

  attribute :assigned_to do |event|
    next unless event.assigned_to

    { id: event.assigned_to.id, email: event.assigned_to.email, display_name: event.assigned_to.display_name, photo_url: event.assigned_to.photo_url }
  end

  belongs_to :campaign, serializer: CampaignSerializer, &:workspace_campaign
end
