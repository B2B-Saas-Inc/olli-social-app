# frozen_string_literal: true

class AddProfileFieldsToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :job_title, :string
    add_column :users, :ai_instructions, :text
  end
end
