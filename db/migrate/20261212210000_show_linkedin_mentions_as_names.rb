# frozen_string_literal: true

# The LinkedIn sync stored posts in LinkedIn's "little text" format, so a tag
# showed as @[Name](urn:li:organization:123) and reserved characters kept their
# backslashes. The sync now stores the text people read on LinkedIn; this
# rewrites what it stored before. Only rows the sync wrote (a LinkedIn post id
# and LinkedIn's markup) are read. Update_columns: nothing else changes.
class ShowLinkedinMentionsAsNames < ActiveRecord::Migration[8.1]
  class Post < ActiveRecord::Base
    self.table_name = "calendar_events"
  end

  # A tag, a hashtag, or an escaped reserved character (Postgres regex).
  MARKUP = <<~'PATTERN'.strip
    (\]\(urn:li:|\{hashtag\||\\[][|{}@()<>\\*_~#])
  PATTERN

  def up
    Post.where(platform: "linkedin").where.not(linkedin_post_id: [nil, ""])
        .where("content ~ ? OR title ~ ?", MARKUP, MARKUP)
        .find_each do |post|
      attributes = { content: Linkedin::Commentary.plain(post.content), title: Linkedin::Commentary.plain(post.title) }
      changed = attributes.reject { |name, value| post[name] == value }
      post.update_columns(changed) if changed.any?
    end
  end

  def down
    # The markup only made the text harder to read; nothing to restore.
  end
end
