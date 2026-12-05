# frozen_string_literal: true

module Ai
  # What SocialPublishing posts from a draft that is written differently for
  # different networks.
  module DraftVersions
    FILE_REMOVED = "The file attached to this draft was removed."

    private

    # The draft's version for the account's network, or nil when the file it
    # names is gone. A file chosen in the request replaces the draft's.
    def draft_post(draft, account, chosen_file)
      version = draft.version_for(account.platform)
      id = version[:media_asset_id]
      file = chosen_file || (id.present? && @workspace.assets.find_by(id: id)) || nil
      return if id.present? && !file

      { content: version[:content], replies: version[:replies], media_asset: file }
    end

    def thread_version(account, replies)
      replies.present? ? { account.platform => { replies: replies } } : {}
    end
  end
end
