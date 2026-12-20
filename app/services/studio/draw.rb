# frozen_string_literal: true

module Studio
  # Makes a template's image on the server and keeps it: ServerRender draws
  # the main design and each other standard shape with the values given, and
  # RenderSaver stores them in the Library as one stack (and opens a draft
  # when asked). For callers with no browser canvas: the draw endpoint, the
  # avatar's tool and the agents.
  class Draw
    LATEST = "latest"
    NEWEST_FIRST = "published_at DESC NULLS LAST, created_at DESC"

    # The RSS item a caller names to fill from: its id, or "latest" for the
    # newest one (of the feed +feed_id+ when given). Nil when none is named.
    # Raises TemplateSchema::Invalid when there is no such item.
    def self.feed_item(workspace, id, feed_id: nil)
      return nil if id.blank?

      items = workspace.rss_feed_items
      item = if id.to_s == LATEST
               items = items.where(rss_feed_id: feed_id) if feed_id.present?
               items.order(Arel.sql(NEWEST_FIRST)).first
             else
               items.find_by(id: id)
             end
      item || raise(TemplateSchema::Invalid, id.to_s == LATEST ? "There is no feed item to fill from yet." : "That feed item was not found.")
    end

    def initialize(template:, user:)
      @template = template
      @user = user
    end

    # +values+ are fill-in values by field key; a field left out keeps the
    # template's sample content. With +feed_item+, the layers bound to the
    # feed ({{title}} and the rest) take the item's words and picture first,
    # as the editor's Fill does, and +values+ go on top. The post text is then
    # the template's caption for the item (its title by default) unless
    # +caption+ is given, and a draft links to the item. Returns RenderSaver's
    # Result. Raises TemplateSchema::Invalid for a template that is not ready,
    # and what RenderSaver#save! raises.
    def call(values: {}, caption: nil, compose: false, feed_item: nil)
      raise TemplateSchema::Invalid, "This template is not ready yet." unless @template.ready?

      drawer = ServerRender.new(template: @template)
      filled = TemplateSchema.normalize_values(@template.definition, values.to_h)
      filled = drawer.values_for_feed_item(feed_item).merge(filled) if feed_item
      caption = caption.presence || feed_caption(filled, feed_item)
      RenderSaver.new(template: @template, user: @user)
                 .save!(files: drawer.call(values: filled), values: filled, caption: caption, compose: compose, feed_item: feed_item)
    end

    private

    def feed_caption(filled, feed_item)
      return nil unless feed_item

      text = filled["caption"]
      text.is_a?(String) && text.present? ? text : feed_item.title
    end
  end
end
