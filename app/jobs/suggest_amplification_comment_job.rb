# frozen_string_literal: true

# Writes one comment suggestion for an amplified post, so the Slack modal can
# offer it at once. Members edit it before anything is sent; failing here only
# leaves the field empty.
class SuggestAmplificationCommentJob < ApplicationJob
  queue_as :low_priority

  def perform(post_id)
    post = AmplificationPost.find_by(id: post_id)
    return unless post && post.suggested_comment.blank? && post.content_preview.present? && post.submitted_by

    result = Ai::ContentGenerationService.new.suggest_comment(post_text: post.content_preview, platform: post.platform,
                                                              workspace: post.workspace, user: post.submitted_by)
    post.update_column(:suggested_comment, result[:content])
  rescue Ai::BaseService::QuotaExceededError, Ai::BaseService::RateLimitError, Ai::BaseService::ProviderError, Faraday::Error => e
    Rails.logger.info("[SuggestAmplificationCommentJob] #{post_id}: #{e.class}")
  end
end
