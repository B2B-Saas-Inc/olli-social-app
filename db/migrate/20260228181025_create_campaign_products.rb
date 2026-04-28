# frozen_string_literal: true

class CreateCampaignProducts < ActiveRecord::Migration[8.1]
  def change
    create_table :campaign_products, id: :uuid do |t|
      t.references :campaign, null: false, foreign_key: true, type: :uuid
      t.references :product,  null: false, foreign_key: true, type: :uuid
      t.timestamps null: false
    end
    add_index :campaign_products, [:campaign_id, :product_id], unique: true

    # Migrate existing product_id data
    reversible do |dir|
      dir.up do
        execute <<~SQL
          INSERT INTO campaign_products (id, campaign_id, product_id, created_at, updated_at)
          SELECT gen_random_uuid(), id, product_id, NOW(), NOW()
          FROM campaigns
          WHERE product_id IS NOT NULL
        SQL
      end
    end

    remove_reference :campaigns, :product, foreign_key: true, type: :uuid
  end
end
