# frozen_string_literal: true

module Ai
  # What SocialPublishing posts from a draft that is written differently for
  # different networks.
  module DraftVersions
    FILE_REMOVED = "The file attached to this draft was removed."

    private

    # The draft's version for the account's network, or nil when a file it
    # names is gone. Files chosen in the request replace the draft's.
    def draft_post(draft, account, chosen_items)
      version = draft.version_for(account.platform)
      items = chosen_items || version[:media_items]
      return if chosen_items.nil? && @workspace.assets.where(id: Social::MediaList.asset_ids(items)).count != items.size

      { content: version[:content], replies: version[:replies], media_items: items }
    end

    def thread_version(account, replies)
      replies.present? ? { account.platform => { replies: replies } } : {}
    end
  end
end
