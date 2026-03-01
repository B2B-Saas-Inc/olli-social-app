# frozen_string_literal: true

class RenameChangesToMetadataInAdminAuditLogs < ActiveRecord::Migration[8.0]
  def change
    rename_column :admin_audit_logs, :changes, :metadata
  end
end
