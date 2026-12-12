# frozen_string_literal: true

require "rails_helper"
require Rails.root.join("db/migrate/20261212210000_show_linkedin_mentions_as_names")

RSpec.describe ShowLinkedinMentionsAsNames do
  let(:workspace) { create(:workspace) }

  def post(**attributes)
    event = create(:calendar_event, workspace: workspace, platform: "linkedin", content: "placeholder")
    event.update_columns(attributes)
    event
  end

  def migrate
    ActiveRecord::Migration.suppress_messages { described_class.new.migrate(:up) }
  end

  it "rewrites the LinkedIn markup the sync stored" do
    synced = post(linkedin_post_id: "urn:li:share:1", title: "@[Haus](urn:li:organization:87085940) hired",
                  content: "@[Haus](urn:li:organization:87085940) hired \\(finally\\) {hashtag|\\#|Hiring}")

    migrate

    expect(synced.reload).to have_attributes(title: "Haus hired", content: "Haus hired (finally) #Hiring")
  end

  it "leaves posts that are not from the LinkedIn sync" do
    written = post(content: "@[Haus](urn:li:organization:87085940) draft")
    plain = post(linkedin_post_id: "urn:li:share:2", content: "Plain (text) #tag")

    expect { migrate }.not_to(change { [written.reload.content, plain.reload.content] })
  end
end
