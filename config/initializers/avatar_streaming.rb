# frozen_string_literal: true

# Avatar streaming feature flag.
#
# Controls whether the SSE streaming endpoint (GET /api/v1/.../ai/avatar/chat_stream)
# is active. When disabled, the endpoint returns 404 and the frontend falls back
# to the synchronous POST /chat endpoint.
#
# Enable by setting the environment variable:
#   AVATAR_STREAMING_ENABLED=true
#
# Default: disabled (false) — streaming is opt-in during the Phase 1 rollout.
AVATAR_STREAMING_ENABLED = ENV.fetch("AVATAR_STREAMING_ENABLED", "false") == "true"
