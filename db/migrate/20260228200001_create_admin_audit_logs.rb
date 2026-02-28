# frozen_string_literal: true

class CreateAdminAuditLogs < ActiveRecord::Migration[8.0]
  def change
    create_table :admin_audit_logs, id: :uuid do |t|
      t.references :admin, null: false, foreign_key: { to_table: :users }, type: :uuid
      t.string :action, null: false
      t.string :resource_type, null: false
      t.string :resource_id
      t.jsonb :changes, default: {}

      t.timestamps
    end

    add_index :admin_audit_logs, :action
    add_index :admin_audit_logs, [:resource_type, :resource_id]
    add_index :admin_audit_logs, :created_at
  end
end
