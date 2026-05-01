# frozen_string_literal: true

module Linkedin
  class MentionsService
    SOCIAL_ACTIONS_ENDPOINT = "/v2/socialActions"
    UGC_POSTS_ENDPOINT = "/v2/ugcPosts"

    def initialize(integration)
      @client = ApiClient.new(integration)
      @integration = integration
    end

    def fetch_mentions(organization_id: nil, count: 20)
      return fetch_organization_mentions(organization_id, count) if organization_id

      fetch_user_mentions(count)
    end

    private

    def fetch_organization_mentions(organization_id, count)
      # Fetch recent org posts and their comments
      post_service = PostService.new(@integration)
      posts = post_service.fetch_organization_posts(organization_id: organization_id, count: count)

      mentions = []

      posts.each do |post|
        comments = fetch_post_comments(post[:urn])
        comments.each do |comment|
          mentions << {
            type: "comment",
            post_urn: post[:urn],
            post_text: post[:text]&.truncate(100),
            comment_urn: comment[:urn],
            comment_text: comment[:text],
            author: comment[:author],
            created_at: comment[:created_at]
          }
        end
      end

      mentions.sort_by { |m| m[:created_at] || Time.at(0) }.reverse.first(count)
    end

    def fetch_user_mentions(count)
      post_service = PostService.new(@integration)
      posts = post_service.fetch_user_posts(count: count)

      mentions = []

      posts.each do |post|
        comments = fetch_post_comments(post[:urn])
        comments.each do |comment|
          mentions << {
            type: "comment",
            post_urn: post[:urn],
            post_text: post[:text]&.truncate(100),
            comment_urn: comment[:urn],
            comment_text: comment[:text],
            author: comment[:author],
            created_at: comment[:created_at]
          }
        end
      end

      mentions.sort_by { |m| m[:created_at] || Time.at(0) }.reverse.first(count)
    end

    def fetch_post_comments(post_urn)
      encoded_urn = CGI.escape(post_urn)
      data = @client.get("#{SOCIAL_ACTIONS_ENDPOINT}/#{encoded_urn}/comments")

      (data["elements"] || []).map do |comment|
        {
          urn: comment["$URN"] || comment["commentUrn"],
          text: comment.dig("message", "text"),
          author: comment["actor"],
          created_at: comment["created"] ? Time.at(comment["created"]["time"] / 1000) : nil
        }
      end
    rescue Faraday::Error => e
      Rails.logger.warn("[LinkedinMentions] Error fetching comments for #{post_urn}: #{e.message}")
      []
    end
  end
end
