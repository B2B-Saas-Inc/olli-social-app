# frozen_string_literal: true

module Ai
  # Avatar read tools shared by AvatarToolRegistry and AvatarTools, so the two
  # cannot drift apart. Each method takes the tool's arguments with symbol keys.
  class WorkspaceReads
    DEFAULT_LIMIT = 20

    INTEGRATIONS_DESCRIPTION = "List the workspace's integrations (LinkedIn, X as twitter, Facebook, " \
                               "Instagram, Slack) and their status. accounts holds the profiles and pages " \
                               "you can publish as; an integration with none cannot be published through " \
                               "by you. Check this before attempting to publish."

    ASSETS_DESCRIPTION = "List the workspace's Library (images, videos, documents, links), as the Library " \
                         "shows it. Use an asset's id to attach it to a post; file_format is its content type. A " \
                         "video with several sizes lists them under sizes, with the network each fits best; " \
                         "attach the main asset and the publish tools send each network its size. " \
                         "thumbnail_url is the first frame, uploaded cover or link preview image."

    COMPOSE_PROMPTS_DESCRIPTION = "List saved compose prompt templates for content generation: the built-in " \
                                  "ones and the workspace's own, each with a category, body, instructions " \
                                  "and variables."

    LEADERBOARD_OFF = "The leaderboard is not enabled for this workspace."

    def initialize(workspace:, user:)
      @workspace = workspace
      @user = user
    end

    def draft(input)
      draft = @workspace.drafts.find(input[:draft_id])

      {
        draft: {
          id: draft.id,
          content: draft.content,
          platform: draft.platform,
          user: name_of(draft.user),
          campaign_id: draft.campaign_id,
          scheduled_for: draft.scheduled_for,
          created_at: draft.created_at,
          updated_at: draft.updated_at
        }
      }
    end

    # Every integration's status, but account details only from
    # SocialAccount.destinations_for.
    def integrations(input)
      Social::AccountSync.backfill_linkedin(@workspace)

      scope = @workspace.integrations.order(:platform, :created_at)
      scope = scope.by_platform(input[:platform]) if input[:platform].present?
      integrations = scope.to_a
      accounts = SocialAccount.destinations_for(@user, @workspace).includes(:integration, :user)
                              .order(:account_type, :name).group_by(&:integration_id)

      {
        integrations: integrations.map { |integration| integration_summary(integration, accounts) },
        total: integrations.size
      }
    end

    def assets(input)
      # The Library lists main assets; other sizes of a video come under each one.
      scope = @workspace.assets.main
      scope = scope.by_type(input[:type]) if input[:type].present?
      assets = scope.includes(:uploader, :sizes).with_attached_file.with_attached_thumbnail.recent
                    .limit(input[:limit] || DEFAULT_LIMIT).to_a

      {
        assets: assets.map { |asset| asset_summary(asset) },
        total: assets.size
      }
    end

    def icps(input)
      scope = @workspace.icps
      scope = scope.search_by_name(input[:search]) if input[:search].present?
      icps = scope.order(name: :asc).limit(input[:limit] || 50).to_a

      {
        icps: icps.map do |icp|
          {
            id: icp.id,
            name: icp.name,
            description: icp.description,
            criteria: icp.criteria,
            campaigns_count: icp.campaigns.count
          }
        end,
        total: icps.size
      }
    end

    def products(input)
      scope = @workspace.products
      scope = scope.search_by_name(input[:search]) if input[:search].present?
      products = scope.order(name: :asc).limit(input[:limit] || 50).to_a

      {
        products: products.map do |product|
          { id: product.id, name: product.name, description: product.description, metadata: product.metadata }
        end,
        total: products.size
      }
    end

    # The prompts the compose screen offers outside a campaign.
    def compose_prompts(input)
      prompts = ComposePrompt.system_prompts.or(ComposePrompt.for_workspace(@workspace.id))
                             .general.by_position.limit(input[:limit] || DEFAULT_LIMIT).to_a

      {
        compose_prompts: prompts.map { |prompt| prompt_summary(prompt) },
        total: prompts.size
      }
    end

    # Closed, like the leaderboard endpoint, while the module is off.
    def leaderboard(input)
      return { success: false, errors: [LEADERBOARD_OFF] } unless module_on?("leaderboard")

      period = input[:period].presence || "month"
      ranked = LeaderboardService.new(@workspace)
                                 .ranking(*LeaderboardService.calendar_range(period), team_id: input[:team_id])

      {
        leaderboard: ranked.first(input[:limit] || 10).map.with_index(1) do |(user, score), rank|
          leaderboard_entry(rank, user, score)
        end,
        period: period,
        total_participants: ranked.size
      }
    end

    # Reading does not create the onboarding record; until there is one, this
    # reports the steps a new record would start with.
    def onboarding_status(_input = {})
      state = @workspace.onboarding_states.find_by(user: @user) || unstarted_onboarding
      checklist = @workspace.checklist_items.for_user(@user.id).order(:created_at)

      {
        completed: state.completed?,
        progress_percentage: state.progress_percentage,
        steps: state.steps,
        checklist: checklist.map do |item|
          { item_key: item.item_key, completed: item.completed?, completed_at: item.completed_at }
        end
      }
    end

    private

    def module_on?(flag)
      FeatureFlagService.flags_for(workspace: @workspace, user: @user)[flag] == true
    end

    def name_of(user)
      user&.display_name.presence || user&.email
    end

    def integration_summary(integration, accounts)
      {
        id: integration.id,
        platform: integration.platform,
        status: integration.status,
        connected_at: integration.connected_at || integration.created_at,
        last_synced_at: integration.last_sync_at,
        accounts: accounts.fetch(integration.id, []).map { |account| account_summary(account) }
      }
    end

    def account_summary(account)
      {
        social_account_id: account.id,
        platform: account.platform,
        account_type: account.account_type,
        name: account.name,
        handle: account.handle,
        connected: account.connected?
      }
    end

    def asset_summary(asset)
      blob = asset.file.blob if asset.file.attached?

      {
        id: asset.id,
        name: asset.name,
        asset_type: asset.asset_type,
        file_format: blob&.content_type || asset.file_format,
        file_size_bytes: blob&.byte_size || asset.file_size_bytes,
        has_file: blob.present?,
        url: asset.url,
        tags: asset.tags,
        thumbnail_url: PublicBlobUrl.for(asset.thumbnail) || asset[:thumbnail_url],
        preview_status: asset.preview_status,
        **asset.dimensions,
        sizes: sizes_of(asset),
        uploaded_by: name_of(asset.uploader),
        created_at: asset.created_at
      }
    end

    # Each size of a video and the networks it is the best fit for. Empty for an
    # asset with one size.
    def sizes_of(asset)
      group = asset.group
      return [] if group.one?

      best = Assets::SizeChoice::TARGET_RATIOS.keys.group_by { |platform| Assets::SizeChoice.best_fit(platform, group)&.id }
      group.map do |size|
        { id: size.id, name: size.name, main: size.rendition_of_id.nil?, **size.dimensions,
          best_for: best.fetch(size.id, []) }
      end
    end

    def prompt_summary(prompt)
      {
        id: prompt.id,
        title: prompt.title,
        category: prompt.category,
        body: prompt.body,
        instructions: prompt.instructions,
        variables: prompt.variables,
        is_system: prompt.is_system,
        created_at: prompt.created_at
      }
    end

    def leaderboard_entry(rank, user, score)
      {
        rank: rank,
        user_name: name_of(user),
        total_points: score[:total],
        posts_published: score[:published],
        total_engagement: score.values_at(:likes, :comments, :shares).sum,
        linkedin_impressions: score[:impressions],
        amplification_actions: score[:amplifications]
      }
    end

    def unstarted_onboarding
      steps = OnboardingState::DEFAULT_STEPS.dup
      steps["workspace_created"] = true if @workspace.owner_id != @user.id
      OnboardingState.new(steps: steps)
    end
  end
end
