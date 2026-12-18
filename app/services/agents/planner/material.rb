# frozen_string_literal: true

module Agents
  class Planner
    # What the planner may base a week's posts on, gathered by code: the
    # author's recent and waiting posts (so it doesn't repeat them), the
    # workspace's live campaigns, links the team saved to its feed, new items
    # from its RSS feeds, public holidays that week, and the workspace's notes
    # for the author. Each campaign and link has an id the planner cites.
    class Material
      RECENT_DAYS = 30
      RECENT_POSTS = 15
      WAITING_POSTS = 10
      CAMPAIGNS = 5
      FEED_DAYS = 21
      FEED_ITEMS = 8
      RSS_DAYS = 14
      RSS_ITEMS = 8
      NOTES_CHARS = 3000

      def initialize(workspace:, author:, week_of:, now: Time.current)
        @workspace = workspace
        @author = author
        @week_of = week_of
        @now = now
      end

      def week_end = @week_of + 6

      # { id => { "kind", "label", "url" or "text" } } for every citable item.
      def sources
        @sources ||= (campaign_sources + feed_sources + rss_sources).to_h
      end

      def campaign(id)
        campaigns.find { |campaign| "campaign:#{campaign.id}" == id.to_s }
      end

      # The subjects the author has covered or has waiting, for checks.
      def covered
        @covered ||= recent_posts.pluck(:text) + waiting_posts
      end

      def to_prompt
        <<~TEXT
          Week: #{@week_of.strftime("%A %-d %B %Y")} to #{week_end.strftime("%A %-d %B %Y")}

          Recent posts by this author (don't repeat these subjects):
          #{lines(recent_posts.map { |post| "#{post[:when]} on #{post[:network]}: #{post[:text]}" })}

          Posts already waiting for this author's approval (don't repeat these either):
          #{lines(waiting_posts)}

          Live campaigns:
          #{lines(sources.select { |_, s| s["kind"] == "campaign" }.map { |id, s| "[#{id}] #{s["label"]}" })}

          Links the team saved:
          #{lines(sources.select { |_, s| s["kind"] == "feed" }.map { |id, s| "[#{id}] #{s["label"]}" })}

          New from the team's feeds:
          #{lines(sources.select { |_, s| s["kind"] == "rss" }.map { |id, s| "[#{id}] #{s["label"]}" })}

          Public holidays this week:
          #{lines(holidays.map { |date, name| "#{date.strftime("%A %-d %B")}: #{name}" })}

          Notes about the company, its audience and this author:
          #{notes.presence || "None."}
        TEXT
      end

      private

      def lines(items)
        items.any? ? items.map { |item| "- #{item}" }.join("\n") : "None."
      end

      def recent_posts
        @recent_posts ||= CalendarEvent.where(workspace: @workspace, user: @author)
                                       .where(status: %i[published scheduled])
                                       .where(scheduled_for: RECENT_DAYS.days.ago(@now)..(week_end + 1).in_time_zone(@workspace.tz))
                                       .where.not(content: [nil, ""])
                                       .order(scheduled_for: :desc).limit(RECENT_POSTS)
                                       .map do |event|
          { when: event.scheduled_for.in_time_zone(@workspace.tz).strftime("%-d %b"),
            network: network(event.platform), text: excerpt(event.content) }
        end
      end

      def waiting_posts
        @waiting_posts ||= @workspace.drafts.waiting_for_approval.where(user: @author)
                                     .order(created_at: :desc).limit(WAITING_POSTS)
                                     .map { |draft| excerpt(draft.content) }.compact_blank
      end

      def campaigns
        @campaigns ||= @workspace.campaigns.status_active
                                 .where("start_date IS NULL OR start_date <= ?", week_end)
                                 .where("end_date IS NULL OR end_date >= ?", @week_of)
                                 .order(:end_date, :created_at).limit(CAMPAIGNS).to_a
      end

      def campaign_sources
        campaigns.map do |campaign|
          text = [campaign.title, campaign.description.to_s.squish.truncate(400)].compact_blank.join(": ")
          ends = campaign.end_date && " (ends #{campaign.end_date.strftime("%-d %B")})"
          ["campaign:#{campaign.id}", { "kind" => "campaign", "label" => "#{text}#{ends}", "text" => text }]
        end
      end

      def feed_sources
        @workspace.feed_items.approved.where(created_at: FEED_DAYS.days.ago(@now)..)
                  .newest_first.limit(FEED_ITEMS).map do |item|
          about = [item.title, item.note, item.description.to_s.squish.truncate(200)].compact_blank.join(" — ")
          ["feed:#{item.id}", { "kind" => "feed", "label" => "#{about} (#{item.url})", "url" => item.url }]
        end
      end

      def rss_sources
        @workspace.rss_feed_items.where(published_at: RSS_DAYS.days.ago(@now)..)
                  .order(published_at: :desc).limit(RSS_ITEMS).map do |item|
          about = [item.title, item.description.to_s.squish.truncate(200)].compact_blank.join(" — ")
          ["rss:#{item.id}", { "kind" => "rss", "label" => "#{about} (#{item.url})", "url" => item.url }]
        end
      end

      def holidays
        @holidays ||= ::Posting::Holidays.new(@workspace).between(@week_of, week_end)
      end

      def notes
        ContextStore::Pack.new(workspace: @workspace, author: @author, brief: "Plan this week's social posts",
                               max_chars: NOTES_CHARS).call.text
      end

      def network(platform)
        Platforms.supported.include?(platform.to_s) ? Platforms.spec(platform).name : platform.to_s.titleize
      end

      def excerpt(text)
        text.to_s.squish.truncate(200).presence
      end
    end
  end
end
