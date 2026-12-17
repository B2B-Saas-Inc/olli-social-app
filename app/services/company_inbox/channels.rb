# frozen_string_literal: true

module CompanyInbox
  # Reads each channel a mailbox may use, one after the other, and sends a
  # reply through the channel its conversation came from.
  class Channels
    ADAPTERS = {
      "messages" => { "twitter" => "X", "facebook" => "MetaGraph", "instagram" => "MetaGraph", "bluesky" => "Bluesky" },
      "comments" => { "facebook" => "MetaComments", "instagram" => "MetaComments", "linkedin" => "LinkedinComments",
                      "bluesky" => "BlueskyReplies", "threads" => "Threads", "youtube" => "Youtube" }
    }.freeze

    def initialize(box)
      @box = box
      @names = box.channels.select { |name| ADAPTERS.dig(name, box.platform) }
    end

    # The checkpoint names the channel being read and holds that channel's own cursor.
    def page(checkpoint)
      name = @names.include?(checkpoint["channel"]) ? checkpoint["channel"] : @names.first
      return [[], {}] unless name

      events, cursor = adapter(name).page(checkpoint["channel"] == name ? checkpoint.fetch("cursor", {}) : {})
      events.each { |event| event[:channel] = name }
      following = @names[@names.index(name) + 1]
      rest = if cursor.present? then { "channel" => name, "cursor" => cursor.deep_stringify_keys }
             elsif following then { "channel" => following }
             else {}
             end
      [events, rest]
    end

    def send_reply(thread, text)
      raise Reply::Refused, "This conversation can no longer be answered from Olli." unless @names.include?(thread.kind)

      adapter(thread.kind).send_reply(thread, text)
    end

    private

    def adapter(name)
      CompanyInbox.const_get(ADAPTERS.fetch(name).fetch(@box.platform)).new(@box)
    end
  end
end
