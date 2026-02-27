
frozen_string_literal: true
puts "Seeding database..."

── Subscription Plans ──
free_plan = SubscriptionPlan.find_or_create_by!(slug: "free") do |plan|
plan.name = "Free"
plan.price_per_user_cents = 0
plan.features = ["basic_campaigns", "basic_drafts", "basic_calendar", "asset_library"]
plan.limits = {
"members" => 3,
"campaigns" => 5,
"drafts" => 50,
"assets" => 100,
"ai_generations" => 10,
"storage_mb" => 500
}
plan.active = true
end

team_plan = SubscriptionPlan.find_or_create_by!(slug: "team") do |plan|
plan.name = "Team"
plan.stripe_price_id = "price_team_monthly"
plan.stripe_product_id = "prod_team"
plan.price_per_user_cents = 2900
plan.features = [
"basic_campaigns", "basic_drafts", "basic_calendar", "asset_library",
"advanced_campaigns", "team_management", "analytics", "integrations",
"amplification", "leaderboard", "ai_content_generation", "prospecting_basic"
]
plan.limits = {
"members" => 25,
"campaigns" => 50,
"drafts" => 500,
"assets" => 1000,
"ai_generations" => 200,
"storage_mb" => 5000,
"integrations" => 5
}
plan.active = true
end

custom_plan = SubscriptionPlan.find_or_create_by!(slug: "custom") do |plan|
plan.name = "Custom"
plan.stripe_price_id = "price_custom_monthly"
plan.stripe_product_id = "prod_custom"
plan.price_per_user_cents = 4900
plan.features = [
"basic_campaigns", "basic_drafts", "basic_calendar", "asset_library",
"advanced_campaigns", "team_management", "analytics", "integrations",
"amplification", "leaderboard", "ai_content_generation", "prospecting_basic",
"prospecting_advanced", "custom_domain", "priority_support", "api_access",
"sso", "advanced_ai", "white_label"
]
plan.limits = {
"members" => 999,
"campaigns" => 999,
"drafts" => 9999,
"assets" => 9999,
"ai_generations" => 999,
"storage_mb" => 50000,
"integrations" => 99
}
plan.active = true
end

puts " Created #{SubscriptionPlan.count} subscription plans"

── Feature Flags ──
default_flags = %w[
ai_content_generation
ai_avatar_chat
ai_voice_synthesis
linkedin_integration
slack_integration
twitter_integration
prospecting_pixel
prospecting_enrichment
amplification
billing_enabled
support_tickets
domain_verification
advanced_analytics
team_management
calendar
asset_library
]

default_flags.each do |flag|
Flipper.enable(flag)
end

puts " Enabled #{default_flags.length} feature flags"

── Development Seed Data ──
if Rails.env.development? || Rails.env.test?

Create admin user
admin = User.find_or_initialize_by(email: "admin@ollie.social")
admin.assign_attributes(
display_name: "Admin User",
password: "password123!",
password_confirmation: "password123!",
superadmin: true,
confirmed_at: Time.current
)
admin.save!

Create regular user
member = User.find_or_initialize_by(email: "member@ollie.social")
member.assign_attributes(
display_name: "Team Member",
password: "password123!",
password_confirmation: "password123!",
confirmed_at: Time.current
)
member.save!

Create test workspace
workspace = Workspace.find_or_initialize_by(slug: "ollie-demo")
workspace.assign_attributes(
name: "Ollie Demo Workspace",
owner: admin,
description: "A demonstration workspace for development and testing.",
settings: {
"allow_public_joining" => false,
"require_invite_approval" => false,
"default_member_role" => "member"
}
)
workspace.save!

Admin membership
WorkspaceMembership.find_or_create_by!(user: admin, workspace: workspace) do |m|
m.role = :admin
m.status = :active
m.joined_at = Time.current
end

Member membership
WorkspaceMembership.find_or_create_by!(user: member, workspace: workspace) do |m|
m.role = :member
m.status = :active
m.joined_at = Time.current
m.invited_by_id = admin.id
end

Workspace subscription (free plan)
WorkspaceSubscription.find_or_create_by!(workspace: workspace) do |sub|
sub.subscription_plan = free_plan
sub.status = :active
sub.current_period_start = Time.current.beginning_of_month
sub.current_period_end = Time.current.end_of_month
sub.user_count = 2
sub.price_per_user_cents = 0
end

Usage quota
UsageQuota.find_or_create_by!(workspace: workspace) do |quota|
quota.subscription_plan = free_plan
quota.limits = free_plan.limits
end

Create a team
team = Team.find_or_create_by!(workspace: workspace, name: "Marketing") do |t|
t.created_by_id = admin.id
end

TeamMembership.find_or_create_by!(team: team, user: admin)
TeamMembership.find_or_create_by!(team: team, user: member)

Create sample campaign
campaign = Campaign.find_or_create_by!(workspace: workspace, title: "Q1 Product Launch") do |c|
c.description = "Coordinate social media push for Q1 product launch"
c.purpose = :awareness
c.status = :active
c.created_by_id = admin.id
c.team = team
c.start_date = Date.current
c.end_date = Date.current + 30.days
end

CampaignAssignment.find_or_create_by!(campaign: campaign, user: admin)
CampaignAssignment.find_or_create_by!(campaign: campaign, user: member)

Create sample draft
Draft.find_or_create_by!(workspace: workspace, user: member, content: "Excited to share our latest product update! #innovation #tech") do |d|
d.platform = "linkedin"
d.campaign = campaign
end

Create sample calendar event
CalendarEvent.find_or_create_by!(workspace: workspace, user: member, title: "Product Launch Post") do |e|
e.content = "Big announcement coming today!"
e.platform = "linkedin"
e.scheduled_for = 3.days.from_now
e.status = :scheduled
e.campaign = campaign
end

Create onboarding state
OnboardingState.find_or_create_by!(user: admin, workspace: workspace) do |o|
o.steps = {
"profile_complete" => true,
"workspace_created" => true,
"first_member_invited" => true,
"first_campaign_created" => true,
"integration_connected" => false
}
end

puts " Created development seed data"
puts " Admin: admin@ollie.social / password123!"
puts " Member: member@ollie.social / password123!"
puts " Workspace: ollie-demo"
end

puts "Seeding complete!"

