# frozen_string_literal: true

module MemberImport
  # Holds a directory read during an OAuth callback until the admin's browser,
  # sent back to the app, asks for it. Only the admin who read it, in the same
  # workspace, gets it back.
  class Store
    TTL = 30.minutes

    def self.write(result, user:, workspace:)
      id = SecureRandom.urlsafe_base64(24)
      Rails.cache.write(key(id), { user_id: user.id, workspace_id: workspace.id, result: result.as_json },
                        expires_in: TTL)
      id
    end

    def self.read(id, user:, workspace:)
      return if id.blank?

      entry = Rails.cache.read(key(id))
      return unless entry && entry[:user_id] == user.id && entry[:workspace_id] == workspace.id

      Directory::Result.from_h(entry[:result])
    end

    def self.key(id) = "member_import:#{id}"
  end
end
