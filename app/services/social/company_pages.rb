# frozen_string_literal: true

module Social
  # The one company page per network that a workspace publishes as. A connection
  # brings every page its owner manages, often other brands' too, so only the
  # chosen one is offered for new posts. Personal accounts are not restricted.
  class CompanyPages
    SETTING = "company_pages"

    def self.refusal(account)
      "#{account.name} is not this workspace's company page. A workspace admin can change it in " \
        "Settings > Integrations."
    end

    def initialize(workspace)
      @workspace = workspace
    end

    # Whether a new post may be addressed to the account.
    def destination?(account)
      account.account_type == "personal" || chosen[account.platform] == account.external_id
    end

    # { platform => external_id } for each network with a page in use.
    def chosen
      @chosen ||= connected.filter_map do |platform, ids|
        id = resolve(platform, ids)
        [platform, id] if ids.include?(id)
      end.to_h
    end

    # Networks with pages connected where an admin still has to pick one.
    def undecided
      connected.keys.reject { |platform| chosen.key?(platform) || stored[platform] == "" }
    end

    # account: an active company account of this workspace, or nil for none.
    def choose!(platform, account)
      @workspace.with_lock do
        pages = stored.merge(platform => account&.external_id.to_s)
        @workspace.update_columns(settings: @workspace.settings.merge(SETTING => pages), updated_at: Time.current)
        pages = @workspace.social_accounts.where(platform: platform, account_type: "organization").where.not(id: account&.id)
        CompanyMailbox.where(workspace: @workspace, social_account_id: pages.select(:id)).delete_all
        follow_in_analytics(account) if platform == "linkedin"
      end
      @chosen = nil
      # The sync imports the new page's posts and removes the old page's.
      LinkedinSyncJob.perform_later(@workspace.id) if platform == "linkedin"
    end

    private

    def stored
      @workspace.settings.to_h[SETTING].to_h
    end

    def connected
      @connected ||= @workspace.social_accounts.status_active.where(account_type: "organization")
                               .pluck(:platform, :external_id)
                               .group_by(&:first)
                               .transform_values { |pairs| pairs.map(&:last).uniq }
    end

    # A stored choice stands even if its page is gone: posts never move to
    # another page by themselves. Without one, an obvious page is used.
    def resolve(platform, ids)
      return stored[platform] if stored.key?(platform)
      return ids.first if ids.one?

      linkedin_selection if platform == "linkedin"
    end

    # The page picked for LinkedIn analytics before there was this choice.
    def linkedin_selection
      settings = @workspace.integrations.primary_linkedin&.platform_settings
      settings.to_h["selected_organization_id"]&.to_s
    end

    # Workspace analytics and sync read the page named on a LinkedIn connection,
    # so only the chosen page's connection keeps one. With no page chosen, no
    # connection keeps one: the sync would otherwise go on importing the old
    # page's posts into this workspace.
    def follow_in_analytics(account)
      keys = %w[selected_organization_id selected_organization_name selected_organization_logo_url]

      @workspace.integrations.by_platform("linkedin").find_each do |integration|
        settings = integration.platform_settings.to_h.except(*keys)
        if account && integration.id == account.integration_id
          settings.merge!("selected_organization_id" => account.external_id,
                          "selected_organization_name" => account.name,
                          "selected_organization_logo_url" => account.avatar_url)
        end
        integration.update!(platform_settings: settings) if settings != integration.platform_settings
      end
    end
  end
end
