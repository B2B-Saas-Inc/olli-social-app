# frozen_string_literal: true

namespace :points do
  # Credits what members did before their workspace's points ledger began.
  # Dry run unless APPLY=1. WORKSPACE=<slug or id> limits it to one workspace.
  #
  #   bin/rails points:backfill                      # report only
  #   APPLY=1 WORKSPACE=acme bin/rails points:backfill
  desc "Credit drafts, published posts, LinkedIn engagement and amplification from before the ledger began"
  task backfill: :environment do
    apply = ENV["APPLY"] == "1"
    workspaces = Workspace.active
    if ENV["WORKSPACE"].present?
      workspaces = workspaces.where(slug: ENV["WORKSPACE"]).or(workspaces.where(id: ENV["WORKSPACE"].to_s[/\A\h{8}-(\h{4}-){3}\h{12}\z/]))
    end

    total = 0
    workspaces.find_each do |workspace|
      result = Points::Reconcile.new(workspace, backfill: true).call(dry_run: !apply)
      total += result.points
      puts "#{workspace.slug}: #{result.entries} entries, #{result.points} points#{" (dry run)" unless apply}"
    end
    puts "Total: #{total} points#{apply ? " credited" : " would be credited; run with APPLY=1 to credit them"}"
  end
end
