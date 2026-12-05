class InstallDefaultComposePrompts < ActiveRecord::Migration[8.1]
  def up
    load Rails.root.join("db/seeds/compose_prompts.rb")
  end

  # Never remove a template someone may have edited.
  def down; end
end
