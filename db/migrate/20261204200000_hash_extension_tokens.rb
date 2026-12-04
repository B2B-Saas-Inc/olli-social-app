# frozen_string_literal: true

# Keep only a SHA-256 digest of each extension token. Tokens already in use are
# digested here, so connected extensions keep working.
#
# Production may already be part of the way there: the April version of this
# migration (20260428000001, removed from the repository by merge 2bc17b1) ran
# there, leaving token_digest in place and no token column. Every step therefore
# checks what it finds, and both databases end up matching db/schema.rb.
#
# The old token column stays, emptied and nullable, so that machines still on
# the previous release get "no such token" rather than an error while this
# deploys. Drop it in a later release.
class HashExtensionTokens < ActiveRecord::Migration[8.0]
  def up
    add_column :extension_tokens, :token_digest, :string unless column_exists?(:extension_tokens, :token_digest)

    if column_exists?(:extension_tokens, :token)
      change_column_null :extension_tokens, :token, true
      execute <<~SQL.squish
        UPDATE extension_tokens
        SET token_digest = encode(sha256(convert_to(token, 'UTF8')), 'hex'), token = NULL
        WHERE token IS NOT NULL
      SQL
    else
      add_column :extension_tokens, :token, :string
    end

    add_index :extension_tokens, :token, unique: true unless index_exists?(:extension_tokens, :token)
    add_index :extension_tokens, :token_digest, unique: true unless index_exists?(:extension_tokens, :token_digest)
  end

  def down
    raise ActiveRecord::IrreversibleMigration, "The tokens cannot be recovered from their digests."
  end
end
