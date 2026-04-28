# frozen_string_literal: true

# Security migration: Replace plaintext extension tokens with SHA-256 digests.
#
# Previously, extension tokens were stored as plaintext UUIDs in the `token`
# column and looked up via direct database comparison. This made them vulnerable
# to timing attacks and meant a database breach would expose all tokens.
#
# After this migration:
# - Tokens are stored as SHA-256 hex digests in the `token_digest` column
# - The plaintext `token` column is removed
# - Existing tokens are hashed in-place during migration
# - The unique index is moved from `token` to `token_digest`
#
# NOTE: Existing Chrome extension users will need to regenerate their tokens
# after this migration runs, since we can no longer return the original
# plaintext token. Coordinate with a frontend notification.
class HashExtensionTokens < ActiveRecord::Migration[8.0]
  def up
    # Add the new digest column for hashed token storage
    add_column :extension_tokens, :token_digest, :string

    # Hash all existing plaintext tokens using SHA-256
    # This preserves the ability to look up tokens by their hash
    ExtensionToken.reset_column_information
    ExtensionToken.find_each do |et|
      if et.read_attribute(:token).present?
        digest = Digest::SHA256.hexdigest(et.read_attribute(:token))
        et.update_column(:token_digest, digest)
      end
    end

    # Add unique index on token_digest for efficient lookups
    add_index :extension_tokens, :token_digest, unique: true

    # Remove the plaintext token column and its index
    remove_index :extension_tokens, :token
    remove_column :extension_tokens, :token
  end

  def down
    # Restore the plaintext token column (data will be lost -- tokens must be regenerated)
    add_column :extension_tokens, :token, :string
    add_index :extension_tokens, :token, unique: true

    # Remove the digest column
    remove_index :extension_tokens, :token_digest
    remove_column :extension_tokens, :token_digest
  end
end
