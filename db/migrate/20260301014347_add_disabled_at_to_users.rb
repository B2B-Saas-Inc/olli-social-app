# frozen_string_literal: true

class AddDisabledAtToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :disabled_at, :datetime
    add_index :users, :disabled_at, where: "disabled_at IS NOT NULL"
  end
end
