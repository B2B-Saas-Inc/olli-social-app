# frozen_string_literal: true

# One visit to a Link in bio page: when, where from, the country, the kind of
# device, whether it was a robot, and a daily-salted hash that counts a visitor
# without a cookie. No IP address, user agent or full referrer is kept.
class BioPageView < ApplicationRecord
  belongs_to :bio_page
  belongs_to :workspace

  scope :people, -> { where(bot: false) }
end
