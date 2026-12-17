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
    )
  }.freeze

  module_function

  def supported = SPECS.keys

  def spec(platform)
    SPECS.fetch(platform.to_s) { raise ArgumentError, "No writer for #{platform}." }
  end
end
