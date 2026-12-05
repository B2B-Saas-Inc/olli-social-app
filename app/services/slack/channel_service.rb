# frozen_string_literal: true

module Slack
  class ChannelService
    def initialize(integration)
      @client = ApiClient.new(integration)
      @integration = integration
    end

    def list_channels(types: "public_channel", limit: 100, cursor: nil)
      params = { types: types, limit: [limit, 200].min, exclude_archived: true }
      params[:cursor] = cursor if cursor.present?

      data = @client.get("conversations.list", params: params)

      channels = (data["channels"] || []).map { |ch| normalize_channel(ch) }

      {
        channels: channels,
        next_cursor: data.dig("response_metadata", "next_cursor")
      }
    end

    def post_message(channel_id:, text:, blocks: nil, thread_ts: nil)
      body = { channel: channel_id, text: text }
      body[:blocks] = blocks if blocks
      body[:thread_ts] = thread_ts if thread_ts

      data = @client.post("chat.postMessage", body: body)

      {
        ts: data["ts"],
        channel: data["channel"],
        message: data["message"]
      }
    end

    def schedule_message(channel_id:, text:, post_at:, blocks: nil)
      body = {
        channel: channel_id,
        text: text,
        post_at: post_at.to_i
      }
      body[:blocks] = blocks if blocks

      data = @client.post("chat.scheduleMessage", body: body)

      {
        scheduled_message_id: data["scheduled_message_id"],
        post_at: data["post_at"],
        channel: data["channel"]
      }
    end

    def channel_info(channel_id)
      data = @client.get("conversations.info", params: { channel: channel_id })

      normalize_channel(data["channel"])
    end

    private

    def normalize_channel(ch)
      {
        id: ch["id"],
        name: ch["name"],
        is_channel: ch["is_channel"],
        is_private: ch["is_private"],
        is_archived: ch["is_archived"],
        topic: ch.dig("topic", "value"),
        purpose: ch.dig("purpose", "value"),
        num_members: ch["num_members"],
        created: ch["created"] ? Time.at(ch["created"]) : nil
      }
    end
  end
end
