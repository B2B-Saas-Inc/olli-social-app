# frozen_string_literal: true

# A post Olli has already published, saved without the checks that guard a
# post still being written.
module PostMetricsHelpers
  def published_post(account, external_id, **attributes)
    event = build(:calendar_event, workspace: account.workspace, user: account.user, social_account: account,
                                   platform: account.platform, integration: account.integration,
                                   author_type: account.account_type, content: "Hello", status: :published,
                                   external_post_id: external_id, scheduled_for: 2.days.ago, published_at: 2.days.ago,
                                   **attributes)
    event.save!(validate: false)
    event
  end
end

RSpec.configure { |config| config.include PostMetricsHelpers }
