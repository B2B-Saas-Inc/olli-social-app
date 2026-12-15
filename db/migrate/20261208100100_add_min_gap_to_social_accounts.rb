# frozen_string_literal: true

class AddMinGapToSocialAccounts < ActiveRecord::Migration[8.0]
  def change
    # Overrides Social::MinGap::DEFAULT_MINUTES for one account; 0 turns the gap off.
    add_column :social_accounts, :min_gap_minutes, :integer
  end
end
