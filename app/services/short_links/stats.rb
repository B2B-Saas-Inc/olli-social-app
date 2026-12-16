# frozen_string_literal: true

module ShortLinks
  # Clicks on a workspace's short links, for the short_links endpoint and the
  # avatar. Bot clicks are counted apart and left out of the totals.
  class Stats
    MAX_LINKS = 200

    # since: count clicks from this time (nil for all time).
    # calendar_event_id / network: limit the links to one post or one network.
    def initialize(workspace, since: nil, calendar_event_id: nil, network: nil, limit: 50)
      @workspace = workspace
      @since = since
      @calendar_event_id = calendar_event_id.presence
      @network = network.presence
      @limit = limit.to_i.clamp(1, MAX_LINKS)
    end

    def as_json(*)
      links = scope.includes(:calendar_event).order(created_at: :desc).limit(@limit).to_a
      counts = click_counts(links.map(&:id))

      {
        since: @since&.iso8601,
        total_clicks: counts.values.sum { |count| count[:people] },
        bot_clicks: counts.values.sum { |count| count[:bots] },
        by_network: by(:network),
        by_device: by(:device),
        links: links.map { |link| link_json(link, counts.fetch(link.id, { people: 0, bots: 0 })) }
      }
    end

    private

    def scope
      links = @workspace.short_links.where.not(network: PreviewLink::NETWORK)
      links = links.where(calendar_event_id: @calendar_event_id) if @calendar_event_id
      links = links.where(network: @network) if @network
      links
    end

    def clicks
      rows = ShortLinkClick.where(workspace_id: @workspace.id, short_link_id: scope.select(:id))
      @since ? rows.where(clicked_at: @since..) : rows
    end

    def click_counts(ids)
      clicks.where(short_link_id: ids).group(:short_link_id, :bot).count
            .each_with_object({}) do |((id, bot), count), all|
        entry = all[id] ||= { people: 0, bots: 0 }
        entry[bot ? :bots : :people] += count
      end
    end

    def by(column)
      clicks.people.group(column).count.sort_by { |_, count| -count }.to_h
    end

    def link_json(link, count)
      event = link.calendar_event
      {
        id: link.id,
        short_url: link.url,
        destination_url: link.destination_url,
        target_url: link.target_url,
        network: link.network,
        clicks: count[:people],
        bot_clicks: count[:bots],
        disabled: link.disabled?,
        created_at: link.created_at,
        post: event && { calendar_event_id: event.id, title: event.title, status: event.status,
                         published_at: event.scheduled_for, url: event.external_post_url }
      }
    end
  end
end
