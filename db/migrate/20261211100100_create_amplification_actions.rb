# frozen_string_literal: true

# One like, comment, repost or self-report by a member on an amplified post.
# A network's response id is kept as proof that the action happened.
class CreateAmplificationActions < ActiveRecord::Migration[8.1]
  def up
    return if table_exists?(:amplification_actions)

    create_table :amplification_actions, id: :uuid do |t|
      t.references :workspace, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.references :amplification_post, type: :uuid, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :user, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.references :social_account, type: :uuid, foreign_key: { on_delete: :nullify }
      t.string :platform, null: false
      t.string :kind, null: false
      t.string :target_post_id
      t.text :body
      t.string :status, null: false, default: "pending"
      t.string :proof_id
      t.string :error_message
      t.string :source, null: false, default: "web"
      t.datetime :verified_at
      t.timestamps
    end
    add_index :amplification_actions, %i[amplification_post_id user_id platform kind], unique: true,
                                                                                      name: "idx_amplification_actions_once"
    add_index :amplification_actions, %i[status updated_at]
  end

  def down
    drop_table :amplification_actions if table_exists?(:amplification_actions)
  end
end
