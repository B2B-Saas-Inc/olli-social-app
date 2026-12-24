# frozen_string_literal: true

module CommentCampaigns
  # "{Sent|Just sent it}!" becomes one of its wordings, picked at random.
  # Groups can sit inside groups. src/utils/commentCampaigns.ts previews the same syntax.
  module Spintax
    GROUP = /\{([^{}]*)\}/

    module_function

    def spin(text)
      spun = text.to_s.dup
      nil while spun.gsub!(GROUP) { Regexp.last_match(1).split("|", -1).sample.to_s }
      spun.strip
    end

    # A brace left over after every group is resolved would be posted as typed.
    def valid?(text) = !spin(text).match?(/[{}]/)
  end
end
