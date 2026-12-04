# frozen_string_literal: true

require "rails_helper"

# What a realtime update needs besides a signed-in connection and a subscription.
RSpec.describe ApplicationCable::Connection do
  describe "a broadcast through Solid Cable" do
    it "is stored where a listener on that channel finds it" do
      SolidCable::Message.broadcast("notifications_1", '{"type":"new_notification"}')

      found = SolidCable::Message.broadcastable(["notifications_1"], 0)

      expect(found.pluck(:payload)).to eq(['{"type":"new_notification"}'])
    end
  end

  describe "the origin of a WebSocket request" do
    # The status of the handshake: -1 once the socket is taken over, 404 refused.
    def handshake(origin)
      env = Rack::MockRequest.env_for(
        "/cable",
        "HTTP_HOST" => "api.ollisocial.com",
        "HTTP_ORIGIN" => origin,
        "HTTP_CONNECTION" => "Upgrade",
        "HTTP_UPGRADE" => "websocket",
        "HTTP_SEC_WEBSOCKET_VERSION" => "13",
        "HTTP_SEC_WEBSOCKET_KEY" => "dGhlIHNhbXBsZSBub25jZQ=="
      )
      described_class.new(ActionCable.server, env).process.first
    end

    ["https://app.ollisocial.com", "https://ollisocial.com"].each do |origin|
      it "accepts the web app at #{origin}" do
        expect(handshake(origin)).to eq(-1)
      end
    end

    it "refuses any other site" do
      expect(handshake("https://evil.example.com")).to eq(404)
    end
  end
end
