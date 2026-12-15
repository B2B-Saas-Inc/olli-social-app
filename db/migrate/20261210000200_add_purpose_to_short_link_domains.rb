# frozen_string_literal: true

# A workspace's own domain is for short links or for its Link in bio page, set up
# and listed separately. Every domain that exists today is a short-link domain;
# any Link in bio page that was pointed at one goes back to the Olli address.
class AddPurposeToShortLinkDomains < ActiveRecord::Migration[8.1]
  def up
    unless column_exists?(:short_link_domains, :purpose)
      add_column :short_link_domains, :purpose, :string, default: "short_links", null: false
    end
    return unless table_exists?(:bio_pages) && column_exists?(:bio_pages, :short_link_domain_id)

    execute("UPDATE bio_pages SET short_link_domain_id = NULL WHERE short_link_domain_id IS NOT NULL")
  end

  def down
    remove_column :short_link_domains, :purpose if column_exists?(:short_link_domains, :purpose)
  end
end
