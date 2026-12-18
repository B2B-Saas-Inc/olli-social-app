class CreatePromptEvals < ActiveRecord::Migration[8.1]
  def change
    return if table_exists?(:prompt_evals)

    create_table :prompt_evals, id: :uuid do |t|
      t.string :prompt_name, null: false
      t.integer :version, null: false
      t.integer :baseline_version
      t.string :status, null: false, default: "running"
      t.jsonb :cases, null: false, default: []
      t.jsonb :summary, null: false, default: {}
      t.decimal :cost_usd, precision: 12, scale: 6, null: false, default: 0
      t.text :error
      t.references :started_by, type: :uuid, foreign_key: { to_table: :users, on_delete: :nullify }
      t.references :accepted_by, type: :uuid, foreign_key: { to_table: :users, on_delete: :nullify }
      t.datetime :accepted_at
      t.datetime :finished_at
      t.timestamps
    end
    add_index :prompt_evals, %i[prompt_name version]
  end
end
