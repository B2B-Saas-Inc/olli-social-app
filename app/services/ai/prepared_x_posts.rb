# frozen_string_literal: true

module Ai
  # X refuses the same text from two accounts. Posts still waiting for
  # confirmation are not saved, so SocialPublishing has to compare them itself.
  module PreparedXPosts
    private

    def repeats_a_prepared_x_post?(account, content)
      return false unless account.platform == "twitter"

      others = SocialAccount.where(id: @pending.posts_prepared_now.pluck("account_id"), platform: "twitter")
                            .where.not(external_id: account.external_id).ids
      @pending.posts_prepared_now.any? do |post|
        others.include?(post["account_id"]) &&
          Social::XDuplicate.normalize(post["content"]) == Social::XDuplicate.normalize(content)
      end
    end
  end
end
