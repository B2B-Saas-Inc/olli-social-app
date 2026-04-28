# frozen_string_literal: true

class AmplificationParticipant < ApplicationRecord
belongs_to :amplification_post
belongs_to :user

# Validations
validates :user_id, uniqueness: { scope: :amplification_post_id, message: "has already participated" }

# Delegate
delegate :workspace, to: :amplification_post
end

