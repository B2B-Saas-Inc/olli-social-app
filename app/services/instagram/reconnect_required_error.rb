# frozen_string_literal: true

module Instagram
  # Instagram will not accept this connection until its owner signs in again.
  class ReconnectRequiredError < ::Social::ReconnectRequiredError
    def initialize(message = "Instagram stopped accepting this connection. Reconnect Instagram in Settings, then try again.")
      super
    end
  end
end
