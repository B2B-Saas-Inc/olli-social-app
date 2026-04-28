# frozen_string_literal: true

class AddIndustryAndCompanySizeToWorkspaces < ActiveRecord::Migration[8.1]
  def change
    add_column :workspaces, :industry, :string
    add_column :workspaces, :company_size, :string
  end
end
