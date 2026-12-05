# frozen_string_literal: true

module Meta
  # Facebook will not accept this connection until its owner signs in again.
  class ReconnectRequiredError < ::Social::ReconnectRequiredError
    def initialize(message = "Facebook stopped accepting this connection. Reconnect Facebook in Settings, then try again.")
      super
    end
  end
end
