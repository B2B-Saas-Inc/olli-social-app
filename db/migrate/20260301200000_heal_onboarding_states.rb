# frozen_string_literal: true

class HealOnboardingStates < ActiveRecord::Migration[8.0]
  def up
    OnboardingState.find_each do |state|
      changed = false
      steps = state.steps.dup

      # workspace_created: any user with an OnboardingState is already in a workspace
      unless steps["workspace_created"]
        steps["workspace_created"] = true
        changed = true
      end

      # profile_complete: user has set a display name
      unless steps["profile_complete"]
        if User.where(id: state.user_id).where.not(display_name: [nil, ""]).exists?
          steps["profile_complete"] = true
          changed = true
        end
      end

      # first_member_invited: workspace has members other than this user
      unless steps["first_member_invited"]
        has_other_members = WorkspaceMembership
          .where(workspace_id: state.workspace_id, status: 0)
          .where.not(user_id: state.user_id)
          .exists?
        if has_other_members
          steps["first_member_invited"] = true
          changed = true
        end
      end

      # first_campaign_created: workspace has at least one campaign
      unless steps["first_campaign_created"]
        if Campaign.where(workspace_id: state.workspace_id).exists?
          steps["first_campaign_created"] = true
          changed = true
        end
      end

      # integration_connected: user has an active integration in this workspace
      unless steps["integration_connected"]
        if Integration.where(workspace_id: state.workspace_id, user_id: state.user_id, status: 0).exists?
          steps["integration_connected"] = true
          changed = true
        end
      end

      next unless changed

      state.steps = steps
      state.completed_at = Time.current if steps.values.all?(true) && state.completed_at.nil?
      state.save!
    end
  end

  def down
    # Not reversible — we cannot know which steps were incorrectly false before
  end
end
