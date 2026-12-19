# frozen_string_literal: true

# The networks Olli's platform writers write for, each described by a
# Platforms::Spec.
module Platforms
  SPECS = {
    "linkedin" => Spec.new(
      platform: "linkedin", name: "LinkedIn", limit: 3000, band: [400, 1300], max_hashtags: 3, links: :inline,
      shape: "It reads as one person's post to their professional network: plain paragraphs of one to three " \
             "sentences, no headings, no markdown, no bullet list longer than five items.",
      guidance: <<~TEXT.strip
        Only the first two lines show before "see more", so the first line carries the point, not a teaser.
        Short paragraphs with a blank line between them. No markdown: LinkedIn shows asterisks as asterisks.
        End when the point is made. A question at the end only if the author really wants answers to it.
      TEXT
    ),
    "twitter" => Spec.new(
      platform: "twitter", name: "X", limit: 280, band: [120, 270], max_hashtags: 1, links: :inline,
      shape: "It is one post that stands on its own under 280 characters: no thread markers like 1/ or 🧵, " \
             "no \"read more below\".",
      guidance: <<~TEXT.strip
        One idea, said plainly. Cut every word that doesn't change the meaning.
        A link counts as 23 characters. No thread markers, no "Thread:".
      TEXT
    ),
    "facebook" => Spec.new(
      platform: "facebook", name: "Facebook", limit: 63_206, band: [80, 700], max_hashtags: 2, links: :inline,
      shape: "It reads as a post to people who follow the author or the page: a few plain sentences or short " \
             "paragraphs, no headings, no markdown.",
      guidance: <<~TEXT.strip
        Only the first few lines show before "See more", so the point goes there.
        Warmer and more personal than LinkedIn: write it the way the author would tell people who know them.
        Short paragraphs with a blank line between them. No markdown: Facebook shows asterisks as asterisks.
      TEXT
    ),
    "instagram" => Spec.new(
      platform: "instagram", name: "Instagram", limit: 2200, band: [100, 900], max_hashtags: 5, links: :none,
      shape: "It reads as the caption for a photo or video: the first line works on its own before \"more\", " \
             "with no links, no headings and no markdown.",
      guidance: <<~TEXT.strip
        This is the caption for an image or video the author adds. Only the first line shows before "more",
        so it carries the point. Links in captions can't be clicked: leave them out, and if it matters, say in
        words where to find something. Hashtags, if any, go at the end.
      TEXT
    ),
    "threads" => Spec.new(
      platform: "threads", name: "Threads", limit: 500, band: [80, 400], max_hashtags: 1, links: :inline,
      shape: "It is one conversational post that stands on its own under 500 characters: no thread markers " \
             "like 1/ or 🧵, no headings.",
      guidance: <<~TEXT.strip
        Conversational: write it the way the author would say it out loud. One idea.
        Threads shows one topic tag, so use a hashtag only if it names the topic.
      TEXT
    ),
    "bluesky" => Spec.new(
      platform: "bluesky", name: "Bluesky", limit: 300, band: [80, 280], max_hashtags: 2, links: :inline,
      shape: "It is one post that stands on its own under 300 characters: no thread markers like 1/ or 🧵, " \
             "no marketing tone.",
      guidance: <<~TEXT.strip
        300 characters, counting each letter and emoji as one, links included. One idea, said plainly.
        People on Bluesky tend to tune out anything that sounds like marketing: write as a person.
      TEXT
    )
  }.freeze

  # Networks whose posts can't go out as text alone: an agent writes the
  # caption and a person adds the image, so nothing picks them by default.
  NEEDS_MEDIA = %w[instagram].freeze

  module_function

  def supported = SPECS.keys

  # The networks by name, as a list: "LinkedIn, X and Bluesky". +connector+
  # joins the last two ("and" or "or").
  def names(connector: "and")
    SPECS.values.map(&:name).to_sentence(two_words_connector: " #{connector} ", last_word_connector: " #{connector} ")
  end

  def spec(platform)
    SPECS.fetch(platform.to_s) { raise ArgumentError, "No writer for #{platform}." }
  end
end
