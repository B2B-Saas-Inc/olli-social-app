# frozen_string_literal: true

class PixelConfig < ApplicationRecord
include WorkspaceScoped
include Auditable

has_many :page_views, primary_key: :pixel_id, foreign_key: :pixel_id, dependent: :destroy, inverse_of: false

# Validations
validates :domain, presence: true
validates :pixel_id, presence: true, uniqueness: true

# Callbacks
before_validation :generate_pixel_id, on: :create

# Scopes
scope :active, -> { where(is_active: true) }
scope :by_domain, ->(domain) { where(domain: domain) }

private

def generate_pixel_id
self.pixel_id ||= "px_#{SecureRandom.hex(12)}"
end
end

