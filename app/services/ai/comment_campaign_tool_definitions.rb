# frozen_string_literal: true

module Ai
  # The avatar's Comment to DM tools as RubyPi definitions. Each calls
  # Ai::CommentCampaignTools, which applies the endpoints' flag, policy and
  # service. Deleting a campaign, which also removes its people, is not offered here.
  module CommentCampaignToolDefinitions
    module_function

    # Turning one on waits for the user's confirmation, held with waiting posts (PendingPublication).
    def call(workspace:, user:, conversation: nil, turn: nil)
      pending = PendingPublication.new(conversation: conversation, turn: turn) if conversation && turn
      tools = CommentCampaignTools.new(workspace: workspace, user: user, pending: pending)
      one = ::RubyPi::Schema.object(campaign_id: id)
      [
        define("get_comment_campaigns", CommentCampaignTools::LIST_DESCRIPTION,
               ::RubyPi::Schema.object(campaign_id: ::RubyPi::Schema.string("UUID of one campaign to read"))) { |args| tools.list(args) },
        define("create_comment_campaign", CommentCampaignTools::CREATE_DESCRIPTION, writable) { |args| tools.create(args) },
        define("update_comment_campaign", CommentCampaignTools::UPDATE_DESCRIPTION, writable(id: true)) { |args| tools.update(args) },
        define("enable_comment_campaign", CommentCampaignTools::ENABLE_DESCRIPTION, one) { |args| tools.enable(args) },
        define("disable_comment_campaign", CommentCampaignTools::DISABLE_DESCRIPTION, one) { |args| tools.disable(args) },
        define("get_comment_campaign_people", CommentCampaignTools::PEOPLE_DESCRIPTION,
               ::RubyPi::Schema.object(campaign_id: id, limit: ::RubyPi::Schema.integer("Default: 20, max: 50"))) { |args| tools.people(args) },
        define("get_comment_campaign_posts", CommentCampaignTools::POSTS_DESCRIPTION,
               ::RubyPi::Schema.object(social_account_id: ::RubyPi::Schema.string("UUID of the account", required: true))) { |args| tools.posts(args) }
      ]
    end

    def define(name, description, parameters, &)
      ::RubyPi::Tool.define(name: name, description: description, category: :comment_campaigns, parameters: parameters, &)
    end

    def id = ::RubyPi::Schema.string("UUID of the campaign", required: true)

    def writable(id: false)
      schema = ::RubyPi::Schema
      properties = {
        name: schema.string("Its name", required: !id),
        social_account_id: schema.string("UUID of the connected Facebook Page or Instagram account"),
        post_external_id: schema.string("A post's id from get_comment_campaign_posts. Leave out to cover every post."),
        post_title: schema.string("That post's title"),
        post_url: schema.string("That post's address"),
        keywords: schema.array(description: "Words that start it when commented", items: schema.string("A keyword")),
        match_mode: schema.string("contains: the comment has a keyword in it; exact: the comment is only a keyword",
                                  enum: CommentCampaign::MATCH_MODES),
        wait_for_reply: schema.boolean("Send the link only once they write back"),
        asks: schema.array(description: "What to ask for politely. Only follow is checked, and only on Instagram.",
                           items: schema.string("An ask", enum: CommentCampaign::ASKS.keys)),
        opening_message: schema.string("With a reply step: the first message, which asks them to reply"),
        follow_message: schema.string("With a checked follow: what someone who does not follow yet is sent, once"),
        message: schema.string("The message the link goes out with"),
        link_url: schema.string("The link, starting with https://"),
        public_reply: schema.string("Public reply under the comment. {Sent|Just sent it}! picks one wording for each comment.")
      }
      schema.object(**(id ? { campaign_id: CommentCampaignToolDefinitions.id } : {}), **properties)
    end
  end
end
