# frozen_string_literal: true

# Usage:
#   rails stripe:backfill_customers              # dry run (prints what would happen)
#   rails stripe:backfill_customers DRY_RUN=false # actually creates customers
#   rails stripe:backfill_customers DRY_RUN=false WORKSPACE_ID=<uuid> # single workspace

namespace :stripe do
  desc "Backfill Stripe customer records for all workspaces missing a stripe_customer_id"
  task backfill_customers: :environment do
    dry_run = ENV.fetch("DRY_RUN", "true") != "false"
    workspace_id = ENV.fetch("WORKSPACE_ID", nil)

    puts "[Stripe Backfill] Starting#{" (DRY RUN)" if dry_run}..."
    puts "[Stripe Backfill] Target: #{workspace_id ? "workspace #{workspace_id}" : "all workspaces"}"

    scope = WorkspaceSubscription.includes(:workspace, :subscription_plan)
    scope = scope.where(workspace_id: workspace_id) if workspace_id
    scope = scope.where(stripe_customer_id: [nil, ""])

    total = scope.count
    puts "[Stripe Backfill] Found #{total} workspace subscriptions without a Stripe customer"

    created = 0
    skipped = 0
    errors  = 0

    scope.find_each do |ws_sub|
      workspace = ws_sub.workspace
      plan = ws_sub.subscription_plan

      unless workspace
        puts "  [skip] WorkspaceSubscription #{ws_sub.id} — workspace missing"
        skipped += 1
        next
      end

      owner = workspace.owner
      email = owner&.email || "workspace-#{workspace.id}@placeholder.ollisocial.com"

      cohort = if ws_sub.manual_override?
                 :manual_team
               elsif plan.nil? || plan.free?
                 :free
               else
                 :stripe_team
               end

      puts "  [#{cohort}] Workspace #{workspace.id} (#{workspace.name}) — #{email}"

      if dry_run
        created += 1 # count as "would create" in dry run
      else
        begin
          customer = Stripe::Customer.create(
            email: email,
            name: workspace.name,
            metadata: {
              workspace_id: workspace.id,
              workspace_slug: workspace.slug,
              plan_slug: plan&.slug || "free",
              manual_override: ws_sub.manual_override?.to_s,
              environment: Rails.env
            }
          )

          ws_sub.update_columns(stripe_customer_id: customer.id)
          puts "    -> Created customer #{customer.id}"
          created += 1
        rescue Stripe::StripeError => e
          puts "    !! ERROR: #{e.message}"
          errors += 1
        end
      end
    end

    puts
    puts "[Stripe Backfill] Complete#{" (DRY RUN)" if dry_run}:"
    if dry_run
      puts "  Would create: #{created}"
    else
      puts "  Created: #{created}"
      puts "  Errors:  #{errors}"
    end
    puts "  Skipped: #{skipped}"
    puts "  Already have customer: #{WorkspaceSubscription.where.not(stripe_customer_id: [nil, ""]).count}"
  end

  desc "Print a summary of Stripe customer backfill status"
  task customer_status: :environment do
    total           = WorkspaceSubscription.count
    with_customer   = WorkspaceSubscription.where.not(stripe_customer_id: [nil, ""]).count
    without_customer = total - with_customer
    manual          = WorkspaceSubscription.where(manual_override: true).count
    free_plan       = WorkspaceSubscription.joins(:subscription_plan)
                                           .where(subscription_plans: { price_per_user_cents: 0 }).count
    paid_plan       = WorkspaceSubscription.joins(:subscription_plan)
                                           .where("subscription_plans.price_per_user_cents > 0").count

    puts "Workspace Subscription Summary:"
    puts "  Total subscriptions:    #{total}"
    puts "  Have Stripe customer:   #{with_customer}"
    puts "  Missing Stripe customer:#{without_customer}"
    puts "  Manual override:        #{manual}"
    puts "  Free plan:              #{free_plan}"
    puts "  Paid plan:              #{paid_plan}"
  end
end
