# frozen_string_literal: true

puts "Seeding database..."

# ── Subscription Plans ──
free_plan = SubscriptionPlan.find_or_initialize_by(slug: "free")
free_plan.assign_attributes(
  name: "Free",
  price_per_user_cents: 0,
  features: ["basic_campaigns", "basic_drafts", "basic_calendar", "asset_library"],
  limits: {
    "members" => 3,
    "campaigns" => 5,
    "drafts" => 50,
    "assets" => 100,
    "ai_generations" => 50,
    "storage_mb" => 500
  },
  active: true
)
free_plan.save!

# Team: $99/month base (includes 3 users), +$29/user for users 4-10 (max 10 seats)
team_plan = SubscriptionPlan.find_or_initialize_by(slug: "team")
team_plan.assign_attributes(
  name: "Team",
  stripe_price_id: ENV.fetch("STRIPE_TEAM_PRICE_ID", "price_team_monthly"),
  stripe_product_id: ENV.fetch("STRIPE_TEAM_PRODUCT_ID", "prod_team"),
  price_per_user_cents: 9900,
  features: [
    "basic_campaigns", "basic_drafts", "basic_calendar", "asset_library",
    "advanced_campaigns", "team_management", "analytics", "integrations",
    "amplification", "leaderboard", "ai_content_generation", "prospecting_basic",
    "compose", "social_inbox", "incentives", "influencers"
  ],
  limits: {
    "members" => 10,
    "campaigns" => 50,
    "drafts" => 500,
    "assets" => 1000,
    "ai_generations" => 2000,
    "storage_mb" => 5000,
    "integrations" => 5
  },
  active: true
)
team_plan.save!

# Custom: contact sales for 10+ users
custom_plan = SubscriptionPlan.find_or_initialize_by(slug: "custom")
custom_plan.assign_attributes(
  name: "Custom",
  stripe_price_id: ENV.fetch("STRIPE_CUSTOM_PRICE_ID", "price_custom_monthly"),
  stripe_product_id: ENV.fetch("STRIPE_CUSTOM_PRODUCT_ID", "prod_custom"),
  price_per_user_cents: 0,
  features: [
    "basic_campaigns", "basic_drafts", "basic_calendar", "asset_library",
    "advanced_campaigns", "team_management", "analytics", "integrations",
    "amplification", "leaderboard", "ai_content_generation", "prospecting_basic",
    "prospecting_advanced", "custom_domain", "priority_support", "api_access",
    "sso", "advanced_ai", "white_label", "compose", "social_inbox",
    "incentives", "influencers"
  ],
  limits: {
    "members" => 999,
    "campaigns" => 999,
    "drafts" => 9999,
    "assets" => 9999,
    "ai_generations" => 999,
    "storage_mb" => 50000,
    "integrations" => 99
  },
  active: true
)
custom_plan.save!

puts "  Created #{SubscriptionPlan.count} subscription plans"

# ── Feature Flags ──
# Feature flags are now managed in PostHog. Module flags (amplify, analytics,
# api_access, incentives, influencers, leaderboard, prospecting, referrals,
# social_inbox) are created and managed in PostHog's Feature Flags UI.
# No seeding needed — flags are evaluated via the PostHog Decide API.
puts "  Feature flags managed by PostHog (skipping local setup)"

# ── Development Seed Data ──
if Rails.env.development? || Rails.env.test?

  # Resolve the seed password from the environment, or generate a random one.
  # Set SEED_PASSWORD in your .env to use a known, stable password during
  # local development (see .env.example for details).
  seed_password = ENV.fetch("SEED_PASSWORD") { SecureRandom.hex(16) }
  using_random  = !ENV.key?("SEED_PASSWORD")

  if using_random
    Rails.logger.warn(
      "[seeds] SEED_PASSWORD not set -- generated a random password. " \
      "Set SEED_PASSWORD in your .env file for a stable dev password. " \
      "The generated password is printed below for this session only."
    )
  end

  # Create admin user
  admin = User.find_or_initialize_by(email: "admin@olli.social")
  admin.assign_attributes(
    display_name: "Admin User",
    password: seed_password,
    password_confirmation: seed_password,
    superadmin: true,
    confirmed_at: Time.current
  )
  admin.save!

  # Create regular user
  member = User.find_or_initialize_by(email: "member@olli.social")
  member.assign_attributes(
    display_name: "Team Member",
    password: seed_password,
    password_confirmation: seed_password,
    confirmed_at: Time.current
  )
  member.save!

  # Create test workspace
  workspace = Workspace.find_or_initialize_by(slug: "olli-demo")
  workspace.assign_attributes(
    name: "olli Demo Workspace",
    owner: admin,
    description: "A demonstration workspace for development and testing.",
    settings: {
      "allow_public_joining" => false,
      "require_invite_approval" => false,
      "default_member_role" => "member"
    }
  )
  workspace.save!

  # Admin membership
  WorkspaceMembership.find_or_create_by!(user: admin, workspace: workspace) do |m|
    m.role = :admin
    m.status = :active
    m.joined_at = Time.current
  end

  # Member membership
  WorkspaceMembership.find_or_create_by!(user: member, workspace: workspace) do |m|
    m.role = :member
    m.status = :active
    m.joined_at = Time.current
    m.invited_by_id = admin.id
  end

  # Workspace subscription (custom plan - all features enabled for dev)
  sub = WorkspaceSubscription.find_or_initialize_by(workspace: workspace)
  sub.assign_attributes(
    subscription_plan: custom_plan,
    status: :active,
    current_period_start: Time.current.beginning_of_month,
    current_period_end: Time.current.end_of_month + 1.year,
    user_count: 2,
    price_per_user_cents: 0
  )
  sub.save!

  # Usage quota
  quota = UsageQuota.find_or_initialize_by(workspace: workspace)
  quota.assign_attributes(
    subscription_plan: custom_plan,
    limits: custom_plan.limits
  )
  quota.save!

  # Create a team
  team = Team.find_or_create_by!(workspace: workspace, name: "Marketing") do |t|
    t.created_by_id = admin.id
  end

  TeamMembership.find_or_create_by!(team: team, user: admin)
  TeamMembership.find_or_create_by!(team: team, user: member)

  # Create sample campaign
  campaign = Campaign.find_or_create_by!(workspace: workspace, title: "Q1 Product Launch") do |c|
    c.description = "Coordinate social media push for Q1 product launch"
    c.purpose = :awareness
    c.status = :active
    c.created_by_id = admin.id
    c.start_date = Date.current
    c.end_date = Date.current + 30.days
  end

  CampaignTeam.find_or_create_by!(campaign: campaign, team: team)
  CampaignAssignment.find_or_create_by!(campaign: campaign, user: admin)
  CampaignAssignment.find_or_create_by!(campaign: campaign, user: member)

  # Create sample draft
  Draft.find_or_create_by!(workspace: workspace, user: member, content: "Excited to share our latest product update! #innovation #tech") do |d|
    d.platform = "linkedin"
    d.campaign = campaign
  end

  # Create sample calendar event
  CalendarEvent.find_or_create_by!(workspace: workspace, user: member, title: "Product Launch Post") do |e|
    e.content = "Big announcement coming today!"
    e.platform = "linkedin"
    e.scheduled_for = 3.days.from_now
    e.status = :scheduled
    e.campaign = campaign
  end

  # Create onboarding state
  OnboardingState.find_or_create_by!(user: admin, workspace: workspace) do |o|
    o.steps = {
      "profile_complete" => true,
      "workspace_created" => true,
      "first_member_invited" => true,
      "first_campaign_created" => true,
      "integration_connected" => false
    }
  end

  puts "  Created development seed data"
  puts "  Admin: admin@olli.social / #{seed_password}"
  puts "  Member: member@olli.social / #{seed_password}"
  puts "  Workspace: olli-demo"

  if using_random
    puts ""
    puts "  WARNING: Using a randomly generated password for this session."
    puts "  Set SEED_PASSWORD in your .env file for a stable development password."
  end
end


# ── System Compose Prompts ──
load Rails.root.join("db/seeds/compose_prompts.rb")

puts "Seeding complete!"
