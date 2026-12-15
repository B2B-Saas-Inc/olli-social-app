# frozen_string_literal: true

# One click on a short link: when, from which network's post, the referring
# site's host, the kind of device and whether it was a bot. No IP address, user
# agent or visitor id is kept.
class ShortLinkClick < ApplicationRecord
  DEVICES = %w[mobile tablet desktop other].freeze

  belongs_to :short_link
  belongs_to :workspace

  scope :people, -> { where(bot: false) }
end
