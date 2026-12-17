# frozen_string_literal: true

module Platforms
  # What one network asks of a post, for the platform writer
  # (Agents::PlatformWriter). Only this spec and its managed prompt differ
  # between networks; the writer's code is shared.
  #
  # - limit: the network's hard length, counted as it counts (Social::PostRules).
  # - band: the length that reads well there, [shortest, longest].
  # - max_hashtags, links: what the post may carry. links is :inline (a link
  #   in the text is fine) or :none.
  # - shape: what Jev checks the post's shape against, written as a fact about
  #   a good post on this network.
  # - guidance: the network's writing notes for the writer's system prompt.
  Spec = Data.define(:platform, :name, :limit, :band, :max_hashtags, :links, :shape, :guidance) do
    def prompt_name = "agent_writer_#{platform}"

    def length_of(text) = Social::PostRules.length_for(platform, text.to_s)

    def to_prompt
      <<~TEXT.strip
        Network: #{name}
        Hard limit: #{limit} characters. Aim for #{band.first}–#{band.last}.
        Hashtags: #{max_hashtags.zero? ? "none" : "at most #{max_hashtags}, only if they help someone find the post"}.
        Links: #{links == :none ? "none in the text" : "only links given in the sources"}.
        #{guidance}
      TEXT
    end
  end
end
