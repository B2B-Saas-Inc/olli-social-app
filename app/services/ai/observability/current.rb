# frozen_string_literal: true

module Ai
  module Observability
    # The trace of the request or job in progress.
    class Current < ActiveSupport::CurrentAttributes
      attribute :trace
    end
  end
end
