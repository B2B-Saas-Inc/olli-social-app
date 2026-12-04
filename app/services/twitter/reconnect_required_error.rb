# frozen_string_literal: true

module Twitter
  # X will not accept this connection until its owner signs in again.
  class ReconnectRequiredError < ::Social::ReconnectRequiredError
    def initialize(message = "X stopped accepting this connection. Reconnect X in Settings, then try again.")
      super
    end
  end
end
