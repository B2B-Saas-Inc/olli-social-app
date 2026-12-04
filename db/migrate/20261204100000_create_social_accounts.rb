# frozen_string_literal: true

# A social account is one publishing destination: a personal profile or a company
# page on LinkedIn, X, Facebook or Instagram. One OAuth connection (integration)
# can grant several of them, e.g. a LinkedIn member plus the pages they administer.
class CreateSocialAccounts < ActiveRecord::Migration[8.0]
  def change
    create_table :social_accounts, id: :uuid do |t|
      t.references :workspace, type: :uuid, null: false, foreign_key: true, index: false
      t.references :user, type: :uuid, null: false, foreign_key: true
      t.references :integration, type: :uuid, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :platform, null: false
      t.string :account_type, null: false
      t.string :external_id, null: false
      t.string :name, null: false
      t.string :handle
      t.string :avatar_url
      t.text :encrypted_access_token
      t.string :encrypted_access_token_iv
      t.integer :status, null: false, default: 0
      t.timestamps
    end

    add_index :social_accounts, %i[integration_id external_id], unique: true
    add_index :social_accounts, %i[workspace_id platform]
  end
end
