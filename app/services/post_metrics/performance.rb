# frozen_string_literal: true

module PostMetrics
  # What a workspace's published posts did, worked out in code so the
  # analytics agent interprets numbers instead of computing them.
  #
  # For each network with at least MIN_POSTS posts that have numbers, it
  # compares groups of posts (weekday, time of day, length, media, link,
  # question, hashtags, author) with the network's usual post. Engagement is
  # likes + comments + shares; the usual post is the median. A group needs
  # MIN_GROUP posts. A post whose numbers were never read is left out, not
  # counted as zero.
  #
  #   PostMetrics::Performance.new(workspace, days: 90).call
  #   # => { "period" => {...}, "networks" => [...], "findings" => [...], "posts" => [...] }
  #
  # Each finding has an id ("linkedin.weekday.tuesday") the agent cites when it
  # saves an insight.
  class Performance
    MIN_POSTS = 10
    MIN_GROUP = 5
    MAX_POSTS = 500
    MAX_FINDINGS = 40
    WEEKDAYS = %w[sunday monday tuesday wednesday thursday friday saturday].freeze
    # [label, first hour, last hour] in the workspace's time zone.
    DAYPARTS = [%w[morning 5 10], %w[midday 11 13], %w[afternoon 14 17], %w[evening 18 22]].freeze
    # Character bands: [short below, long from].
    LENGTH_BANDS = { "twitter" => [120, 220], "bluesky" => [120, 220], "threads" => [150, 350] }.freeze
    DEFAULT_LENGTH_BAND = [400, 1200].freeze
    POST_CHARS = 280

    # The part of the day an hour (0-23, workspace time) falls in.
    def self.daypart(hour)
      DAYPARTS.find { |_, first, last| hour.between?(first.to_i, last.to_i) }&.first || "night"
    end

    def initialize(workspace, days: 90)
      @workspace = workspace
      @days = days.to_i.clamp(7, 365)
      @zone = workspace.tz
    end

    def call
      rows = posts.filter_map { |post| row(post) }
      by_network = rows.group_by { |row| row[:network] }
      networks = by_network.map { |network, list| network_summary(network, list) }
      findings = by_network.select { |_, list| list.size >= MIN_POSTS }
                           .flat_map { |network, list| findings_for(network, list) }
      {
        "period" => { "days" => @days, "since" => since.iso8601, "time_zone" => @zone.tzinfo.name },
        "networks" => networks.sort_by { |n| -n["posts"] },
        "findings" => findings.sort_by { |f| -f["lift"].abs }.first(MAX_FINDINGS),
        "posts" => notable(by_network)
      }
    end

    private

    def since = @days.days.ago.beginning_of_day

    def posts
      @workspace.calendar_events.status_published
                .where(platform: Coverage::NETWORKS, published_at: since..)
                .includes(:user).order(published_at: :desc).limit(MAX_POSTS)
    end

    def row(post)
      metrics = post.performance_metrics.to_h
      counts = %w[likes comments shares].map { |key| metrics[key] }
      return nil if counts.all?(&:nil?)

      text = post.content.to_s
      at = (post.published_at || post.scheduled_for).in_time_zone(@zone)
      {
        id: post.id, network: post.platform, text: text, at: at, author_id: post.user_id,
        author: post.user&.full_name, engagement: counts.sum(&:to_i),
        media: post.media_asset_id.present? || Array(post.media_items).any?,
        reach: (metrics["impressions"] || metrics["views"])&.to_i
      }
    end

    def network_summary(network, list)
      { "network" => network, "posts" => list.size, "median_engagement" => median(list.pluck(:engagement)),
        "enough_for_findings" => list.size >= MIN_POSTS }
    end

    def findings_for(network, list)
      usual = median(list.pluck(:engagement))
      groups(network, list).filter_map do |factor, group, members|
        next if members.size < MIN_GROUP || members.size == list.size

        value = median(members.pluck(:engagement))
        lift = usual.positive? ? ((value - usual) / usual.to_f).round(2) : 0.0
        { "id" => [network, factor, group].join("."), "network" => network, "factor" => factor, "group" => group,
          "author" => (members.first[:author] if factor == "author"), "posts" => members.size,
          "median_engagement" => value, "network_median_engagement" => usual, "lift" => lift }.compact
      end
    end

    # [factor, group, rows] for every way of splitting the network's posts.
    def groups(network, list)
      split = lambda do |factor, &key|
        list.group_by(&key).map { |group, members| [factor, group.to_s, members] }
      end
      split.call("weekday") { |r| WEEKDAYS[r[:at].wday] } +
        split.call("time_of_day") { |r| daypart(r[:at].hour) } +
        split.call("length") { |r| length_band(network, r[:text]) } +
        split.call("media") { |r| r[:media] ? "with_media" : "text_only" } +
        split.call("link") { |r| r[:text].match?(%r{https?://}) ? "with_link" : "no_link" } +
        split.call("question") { |r| r[:text].strip.end_with?("?") ? "ends_with_question" : "no_closing_question" } +
        split.call("hashtags") { |r| r[:text].match?(/(?<!\w)#\w/) ? "with_hashtags" : "no_hashtags" } +
        split.call("author") { |r| r[:author_id] }
    end

    def daypart(hour) = self.class.daypart(hour)

    def length_band(network, text)
      short, long = LENGTH_BANDS.fetch(network, DEFAULT_LENGTH_BAND)
      size = text.length
      if size < short then "short"
      elsif size >= long then "long"
      else "medium"
      end
    end

    # The three best and three weakest posts on each network, as examples.
    def notable(by_network)
      by_network.flat_map do |network, list|
        ranked = list.sort_by { |r| -r[:engagement] }
        (ranked.first(3).map { |r| post_entry(r, "best") } + ranked.last(3).reverse.map { |r| post_entry(r, "weakest") })
          .uniq { |entry| entry["id"] }
          .each { |entry| entry["network"] = network }
      end
    end

    def post_entry(row, rank)
      { "id" => row[:id], "rank" => rank, "author" => row[:author], "author_id" => row[:author_id],
        "published_at" => row[:at].iso8601, "engagement" => row[:engagement], "reach" => row[:reach],
        "text" => row[:text].truncate(POST_CHARS) }
    end

    def median(values)
      return 0 if values.empty?

      sorted = values.sort
      mid = sorted.size / 2
      sorted.size.odd? ? sorted[mid] : ((sorted[mid - 1] + sorted[mid]) / 2.0).round(1)
    end
  end
end
