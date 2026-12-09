# frozen_string_literal: true

module BioPages
  # The numbers behind a page's Analytics tab. Views come from bio_page_views,
  # clicks from short_link_clicks on the page's bio links. Robots are left out of
  # every count. A visitor is a daily-salted hash, so one person who comes back
  # on another day counts once on each day: the totals say "visitors" per day.
  class Analytics
    MAX_DAYS = 180
    DEFAULT_DAYS = 30
    TOP = 8

    def initialize(page, days:)
      @page = page
      @days = days.clamp(1, MAX_DAYS)
      @since = (@days - 1).days.ago.beginning_of_day
    end

    def self.allowed_days(workspace, requested)
      requested = requested.to_i.positive? ? requested.to_i : DEFAULT_DAYS
      limit = Access.analytics_days(workspace)
      [requested, limit || MAX_DAYS, MAX_DAYS].min
    end

    def as_json(*)
      views = views_scope
      clicks = clicks_scope
      view_count = views.count
      click_count = clicks.count
      { days: @days, since: @since.to_date.iso8601,
        totals: { views: view_count, visitors: views.where.not(visitor_hash: nil).distinct.count(:visitor_hash),
                  clicks: click_count, click_rate: view_count.zero? ? 0 : (click_count * 100.0 / view_count).round(1) },
        daily: daily(views, clicks), sources: sources(views), countries: countries(views), devices: devices(views),
        links: links(clicks) }
    end

    private

    def views_scope
      @page.views.where(viewed_at: @since..).where(bot: false)
    end

    def clicks_scope
      ShortLinkClick.joins(:short_link).where(short_links: { bio_item_id: @page.items.select(:id) })
                    .where(clicked_at: @since..).where(bot: false)
    end

    def daily(views, clicks)
      view_by_day = views.group("DATE(viewed_at)").count
      click_by_day = clicks.group("DATE(short_link_clicks.clicked_at)").count
      (0...@days).map do |offset|
        day = (@since + offset.days).to_date
        { date: day.iso8601, views: view_by_day[day] || 0, clicks: click_by_day[day] || 0 }
      end
    end

    def sources(views)
      views.group(:source).order(Arel.sql("COUNT(*) DESC")).limit(TOP).count.map { |name, count| { name: name, count: count } }
    end

    def countries(views)
      views.group(:country).order(Arel.sql("COUNT(*) DESC")).limit(TOP).count.map { |name, count| { name: name, count: count } }
    end

    def devices(views)
      views.group(:device).order(Arel.sql("COUNT(*) DESC")).count.map { |name, count| { name: name, count: count } }
    end

    def links(clicks)
      counts = clicks.group("short_links.bio_item_id").count
      @page.items.links.map { |item| { id: item.id, title: item.title.presence || item.url, url: item.url, clicks: counts[item.id] || 0 } }
                       .sort_by { |row| -row[:clicks] }
    end
  end
end
