# frozen_string_literal: true

module Linkedin
  # LinkedIn will not accept this connection until its owner signs in again.
  class ReconnectRequiredError < ::Social::PublishError
    def initialize(message = "LinkedIn stopped accepting this connection. Reconnect LinkedIn in Settings, then try again.")
      super
    end
  end
end
