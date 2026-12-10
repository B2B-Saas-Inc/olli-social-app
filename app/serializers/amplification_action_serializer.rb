# frozen_string_literal: true

module AmplificationActionSerializer
  def self.call(action)
    {
      id: action.id,
      platform: action.platform,
      kind: action.kind,
      status: action.status,
      proof_id: action.proof_id,
      error_message: action.error_message,
      source: action.source,
      verified_at: action.verified_at&.iso8601,
      created_at: action.created_at&.iso8601
    }
  end
end
