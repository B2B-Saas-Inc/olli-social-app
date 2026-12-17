# frozen_string_literal: true

# Published posts with numbers, for the analytics agent's specs.
module PostNumbers
  # +count+ LinkedIn posts by +user+, published over the last days, each with
  # +likes+ likes. +content+ may be a proc of the post's index.
  def published_with_numbers(workspace, user: workspace.owner, count: 1, likes: 10, content: "A post.", platform: "linkedin")
    Array.new(count) do |i|
      text = content.respond_to?(:call) ? content.call(i) : content
      metrics = { "likes" => likes, "comments" => 0, "shares" => 0, "impressions" => likes * 20 }
      create(:calendar_event, workspace: workspace, user: user, platform: platform, status: :published,
                              published_at: (i + 1).days.ago, scheduled_for: (i + 1).days.ago, content: text,
                              linkedin_metrics: platform == "linkedin" ? metrics : {},
                              post_metrics: platform == "linkedin" ? {} : metrics)
    end
  end
end

RSpec.configure { |config| config.include PostNumbers }
