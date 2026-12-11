# frozen_string_literal: true

# A Feed card (spec 6.3, 11.2). The picture is served by the API from Olli's
# own copy, never hot-linked; width and height let the card reserve its space.
class FeedItemSerializer
  include JSONAPI::Serializer

  set_type :feed_item

  attributes :source_type, :status, :url, :canonical_url, :title, :body_text, :site_name, :description,
             :quote, :note, :clip_origin, :image_width, :image_height,
             :approved_at, :dismissed_at, :pinned_at, :created_at, :updated_at

  attribute :pinned, &:pinned?

  # The API path of the picture, or nil while there is none.
  attribute :image_path do |item|
    "/v1/workspaces/#{item.workspace_id}/feed_items/#{item.id}/image" if item.image.attached?
  end

  # A picture is still being copied.
  attribute :image_pending do |item|
    !item.image.attached? && item.image_source_url.present?
  end

  attribute :submitted_by do |item|
    FeedItemSerializer.person(item.submitted_by)
  end

  attribute :approved_by do |item|
    FeedItemSerializer.person(item.approved_by)
  end

  # Further clips of the same waiting link, with who sent them.
  attribute :additional_clips do |item|
    clips = Array(item.additional_clips)
    people = User.where(id: clips.filter_map { |c| c["user_id"] }).index_by(&:id)
    clips.map { |c| c.slice("quote", "note", "at").merge("submitted_by" => FeedItemSerializer.person(people[c["user_id"]])) }
  end

  # The post a synced item came from, for "Reshare".
  attribute :calendar_event_id do |item|
    item.source_id if item.post?
  end

  # A post's impressions (or views, where the network counts those), as last read.
  attribute :impressions do |item, params|
    event = FeedItemSerializer.event_for(item, params)
    metrics = event&.performance_metrics || {}
    (metrics["impressions"] || metrics["views"])&.to_i
  end

  # Who asked the team to amplify the post (spec 6.3, D2), if anyone did.
  attribute :amplify_requested_by do |item, params|
    event = FeedItemSerializer.event_for(item, params)
    next unless event

    keys = [event.external_post_id, event.linkedin_post_id].compact_blank
    request = item.workspace.amplification_posts.includes(:submitted_by)
                  .where(original_post_id: keys).or(item.workspace.amplification_posts.where(post_url: item.url))
                  .order(:created_at).first
    FeedItemSerializer.person(request&.submitted_by)
  end

  # Whether an automation has already scheduled a post from this item (spec 7.2),
  # loaded once per page (params[:automated]).
  attribute :automation_scheduled do |item, params|
    automated = params.is_a?(Hash) ? params[:automated] : nil
    automated ? automated.include?(item.id) : FeedItemSerializer.automated_ids([item]).include?(item.id)
  end

  def self.automated_ids(items)
    ids = items.map(&:id)
    return Set.new if ids.empty?

    AutomationRun.real.where(feed_item_id: ids, status: %w[scheduled held]).distinct.pluck(:feed_item_id).to_set
  end

  # The calendar events behind a page of post items, loaded once (params[:events]).
  def self.event_for(item, params)
    return unless item.post? && item.source_id

    events = params.is_a?(Hash) ? params[:events] : nil
    events ? events[item.source_id] : CalendarEvent.find_by(id: item.source_id)
  end

  def self.events_for(items)
    ids = items.select(&:post?).filter_map(&:source_id)
    ids.empty? ? {} : CalendarEvent.where(id: ids).index_by(&:id)
  end

  def self.person(user)
    return unless user

    { id: user.id, display_name: user.display_name.presence || user.full_name, photo_url: user.photo_url }
  end
end
