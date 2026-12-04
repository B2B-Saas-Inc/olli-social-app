# frozen_string_literal: true

# Keep only a SHA-256 digest of each extension token. Tokens already in use are
# digested here, so connected extensions keep working.
#
# The old token column stays, emptied and nullable, so that machines still on
# the previous release get "no such token" rather than an error while this
# deploys. Drop it in a later release.
class HashExtensionTokens < ActiveRecord::Migration[8.0]
  def up
    add_column :extension_tokens, :token_digest, :string
    add_index :extension_tokens, :token_digest, unique: true
    change_column_null :extension_tokens, :token, true

    execute <<~SQL.squish
      UPDATE extension_tokens
      SET token_digest = encode(sha256(convert_to(token, 'UTF8')), 'hex'), token = NULL
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration, "The tokens cannot be recovered from their digests."
  end
end
