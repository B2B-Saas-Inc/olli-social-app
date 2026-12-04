# frozen_string_literal: true

module Social
  # Turns an OAuth connection into the publishing destinations it grants.
  class AccountSync
    # LinkedIn connections made before social accounts existed.
    def self.backfill_linkedin(workspace)
      workspace.integrations.active_integrations.by_platform("linkedin")
               .where.missing(:social_accounts)
               .find_each { |integration| new(integration).linkedin_from_settings }
    end

    def initialize(integration)
      @integration = integration
    end

    # accounts: hashes with :external_id, :account_type, :name and optionally
    # :handle, :avatar_url, :access_token.
    # replace: deactivate accounts of this connection that are not in the list.
    def upsert(accounts, replace: false)
      records = accounts.map { |attributes| save_account(attributes) }

      if replace
        @integration.social_accounts.where.not(external_id: records.map(&:external_id)).find_each do |stale|
          stale.update!(status: :inactive, access_token: nil)
        end
      end

      records
    end

    # LinkedIn accounts already described by the stored connection. No API calls,
    # so connections made before social accounts existed work right away.
    def linkedin_from_settings
      settings = @integration.platform_settings || {}
      accounts = []

      if settings["linkedin_user_id"].present?
        accounts << { external_id: settings["linkedin_user_id"], account_type: "personal",
                      name: settings["display_name"].presence || "LinkedIn profile",
                      avatar_url: settings["profile_picture_url"] }
      end

      if settings["selected_organization_id"].present?
        accounts << { external_id: settings["selected_organization_id"].to_s, account_type: "organization",
                      name: settings["selected_organization_name"].presence || "LinkedIn page",
                      avatar_url: settings["selected_organization_logo_url"] }
      end

      upsert(accounts)
    end

    # The member's profile plus every company page they administer.
    def linkedin
      linkedin_from_settings

      pages = ::Linkedin::OrganizationService.new(@integration).fetch_organizations
      upsert(pages.map do |page|
        { external_id: page[:id].to_s, account_type: "organization",
          name: page[:name].presence || "LinkedIn page", handle: page[:vanity_name],
          avatar_url: page[:logo_url] }
      end)

      # An empty list also means "LinkedIn refused or timed out", so pages are
      # only retired when LinkedIn actually returned some.
      retire_linkedin_pages(pages) if pages.any?

      @integration.social_accounts.status_active.reload
    end

    private

    def retire_linkedin_pages(pages)
      @integration.social_accounts
                  .where(account_type: "organization")
                  .where.not(external_id: pages.map { |page| page[:id].to_s })
                  .find_each { |stale| stale.update!(status: :inactive) }
    end

    def save_account(attributes)
      record = @integration.social_accounts.find_or_initialize_by(external_id: attributes.fetch(:external_id).to_s)
      # The owner's personal-or-company choice survives reconnecting.
      keep_type = record.persisted? && SocialAccount::OWNER_TYPED_PLATFORMS.include?(record.platform)

      record.assign_attributes(
        workspace: @integration.workspace,
        user: @integration.user,
        platform: @integration.platform,
        account_type: keep_type ? record.account_type : attributes.fetch(:account_type),
        name: attributes.fetch(:name),
        handle: attributes[:handle],
        avatar_url: attributes[:avatar_url].to_s.start_with?("https://") ? attributes[:avatar_url] : nil,
        status: :active
      )
      record.access_token = attributes[:access_token] if attributes.key?(:access_token)
      record.save!
      record
    end
  end
end
