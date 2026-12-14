# frozen_string_literal: true

module BrandFonts
  # Keeps a copy of a Google Fonts family a brand kit uses (GoogleFiles).
  class GoogleFilesJob < ApplicationJob
    queue_as :default
    retry_on Faraday::Error, wait: :polynomially_longer, attempts: 3

    def perform(family)
      GoogleFiles.fetch!(family)
      # Pages drawn in the brand pick the files up on their next render.
      PublicBioPagesController.forget_all
    end
  end
end
