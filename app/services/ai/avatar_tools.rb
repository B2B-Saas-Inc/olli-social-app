# frozen_string_literal: true

module Ai
  # Backward-compatible alias for the refactored AvatarToolsFacade.
  #
  # Existing callers that reference Ai::AvatarTools will continue to work
  # transparently. New code should prefer Ai::AvatarToolsFacade directly.
  #
  # The original 1,374-line god object has been decomposed into individual
  # tool classes under app/services/ai/avatar_tools/. See MEDIUM-2 in the
  # audit report for context.
  class AvatarTools < AvatarToolsFacade; end
end
