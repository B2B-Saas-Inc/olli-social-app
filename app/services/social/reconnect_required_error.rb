# frozen_string_literal: true

module Social
  # A network will not accept this connection until its owner signs in again.
  # Each network raises its own subclass, with its own wording.
  class ReconnectRequiredError < PublishError; end
end
