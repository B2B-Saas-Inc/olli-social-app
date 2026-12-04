# frozen_string_literal: true

require "rails_helper"
require Rails.root.join("db/migrate/20261204200000_hash_extension_tokens").to_s

# The migration has to run on two shapes of extension_tokens: the one in the
# repository before it, and the one production was left in by the April version.
RSpec.describe HashExtensionTokens do
  let(:connection) { ActiveRecord::Base.connection }
  let(:workspace) { create(:workspace) }
  let(:token) { workspace.owner.extension_tokens.create!(workspace: workspace) }

  # Postgres rolls back schema changes with the rest of the transaction.
  def in_discarded_schema
    ActiveRecord::Base.transaction(requires_new: true) do
      yield
      raise ActiveRecord::Rollback
    end
  ensure
    connection.schema_cache.clear!
    ExtensionToken.reset_column_information
  end

  def migrate
    migration = described_class.new
    migration.verbose = false
    migration.migrate(:up)
    connection.schema_cache.clear!
  end

  def row
    connection.select_one("SELECT * FROM extension_tokens WHERE id = #{connection.quote(token.id)}")
  end

  def expect_final_shape
    expect(connection.columns(:extension_tokens).select { |c| c.name.start_with?("token") }.to_h { |c| [c.name, c.null] })
      .to eq("token" => true, "token_digest" => true)
    expect(connection.indexes(:extension_tokens).select(&:unique).flat_map(&:columns)).to include("token", "token_digest")
  end

  it "digests the tokens of a table that has not seen either version" do
    token

    in_discarded_schema do
      connection.remove_column :extension_tokens, :token_digest
      connection.execute("UPDATE extension_tokens SET token = 'plain-token'")
      connection.change_column_null :extension_tokens, :token, false

      migrate

      expect_final_shape
      expect(row).to include("token" => nil, "token_digest" => Digest::SHA256.hexdigest("plain-token"))
    end
  end

  it "runs where the April version already did, keeping its digests" do
    token

    in_discarded_schema do
      connection.remove_column :extension_tokens, :token

      migrate

      expect_final_shape
      expect(row).to include("token" => nil, "token_digest" => Digest::SHA256.hexdigest(token.raw_token))
    end
  end
end
