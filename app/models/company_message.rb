# frozen_string_literal: true

class CompanyMessage < ApplicationRecord
  belongs_to :company_conversation
  attr_encrypted :body, key: Integration::ENCRYPTION_KEY, algorithm: "aes-256-gcm"
end
