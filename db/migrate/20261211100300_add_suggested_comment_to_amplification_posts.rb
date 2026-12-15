# frozen_string_literal: true

# A comment suggestion written once per amplified post, so a Slack modal can
# offer it without waiting for the AI.
class AddSuggestedCommentToAmplificationPosts < ActiveRecord::Migration[8.1]
  def change
    add_column :amplification_posts, :suggested_comment, :text, if_not_exists: true
  end
end
