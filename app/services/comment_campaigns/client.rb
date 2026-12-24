# frozen_string_literal: true

module CommentCampaigns
  # The Graph API calls a comment campaign makes for one Page or Instagram account.
  class Client
    POSTS = 25
    WEBHOOK_FIELDS = { "facebook" => %w[feed messages], "instagram" => %w[comments messages] }.freeze

    def initialize(account)
      @account = account
      @facebook = account.platform == "facebook"
      token = @facebook ? account.access_token : Instagram::ConnectionToken.call(account.integration)
      @http = Social::Http.connection(headers: { "Authorization" => "Bearer #{token}" })
    end

    # Meta allows one private reply per comment, for seven days. Returns the
    # person's messaging id, which later messages and the follow check need.
    def private_reply(comment_id, text)
      send_message({ comment_id: comment_id }, text)
    end

    def message(person_id, text)
      send_message({ id: person_id }, text, **(@facebook ? { messaging_type: "RESPONSE" } : {}))
    end

    def public_reply(comment_id, text)
      Social::Http.parse(@http.post(url(comment_id, @facebook ? "comments" : "replies"), message: text))
    end

    # true, false, or nil when Instagram does not say.
    def follow_status(person_id)
      answer = get(url(person_id), fields: "is_user_follow_business")["is_user_follow_business"]
      answer if [true, false].include?(answer)
    end

    def posts
      if @facebook
        rows(url(@account.external_id, "published_posts"), fields: "id,message,permalink_url", limit: POSTS)
          .map { |row| { id: row["id"], title: row["message"].to_s.truncate(120), url: row["permalink_url"] } }
      else
        rows(url(@account.external_id, "media"), fields: "id,caption,permalink", limit: POSTS)
          .map { |row| { id: row["id"], title: row["caption"].to_s.truncate(120), url: row["permalink"] } }
      end
    end

    # The newest top-level comments on a post.
    def comments(post_id)
      if @facebook
        rows(url(post_id, "comments"), filter: "toplevel", order: "reverse_chronological", limit: 100,
                                       fields: "id,from{id,name},message,created_time")
          .map { |row| comment(post_id, row, row.dig("from", "id"), row.dig("from", "name"), row["message"], row["created_time"]) }
      else
        rows(url(post_id, "comments"), fields: "id,text,username,timestamp", limit: 50)
          .map { |row| comment(post_id, row, nil, row["username"], row["text"], row["timestamp"]) }
      end
    end

    # Asks Meta to notify Olli of this account's comments and messages. Setting
    # the fields replaces the old list, so the ones already there are kept.
    def subscribe!
      endpoint = url(@account.external_id, "subscribed_apps")
      app = rows(endpoint).find { |row| row["id"] == ENV["FACEBOOK_APP_ID"] }
      current = Array(app&.dig("subscribed_fields")).map { |field| field.is_a?(Hash) ? field["name"] : field }
      fields = (current + WEBHOOK_FIELDS.fetch(@account.platform)).compact.uniq
      result = Social::Http.parse(@http.post(endpoint, subscribed_fields: fields.join(",")))
      raise Social::PublishError, "Meta did not turn on comment notifications." unless result["success"]
    end

    private

    def send_message(recipient, text, **extra)
      body = { recipient: recipient, message: { text: text } }.merge(extra).to_json
      response = @http.post(url(@account.external_id, "messages"), body, "Content-Type" => "application/json")
      Social::Http.parse(response)["recipient_id"]
    end

    def comment(post_id, row, author_id, name, text, time)
      { id: row["id"], post_ids: [post_id], author_id: author_id, name: name, text: text, at: Time.iso8601(time) }
    end

    def get(address, **params) = Social::Http.parse(@http.get(address, params))
    def rows(address, **params) = get(address, **params).fetch("data")

    def url(id, edge = nil)
      raise ArgumentError, "Unexpected Meta id" unless id.to_s.match?(/\A[\w.:-]+\z/)

      [Meta::OAuthService.graph_url, id, edge].compact.join("/")
    end
  end
end
