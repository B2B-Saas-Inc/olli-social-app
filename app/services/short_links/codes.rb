# frozen_string_literal: true

module ShortLinks
  # Random codes of letters and digits: 62^7 is about 3.5 trillion, and they are
  # not sequential, so nobody can walk through other workspaces' links.
  module Codes
    ALPHABET = [*"a".."z", *"A".."Z", *"0".."9"].freeze

    def self.generate(length = Config::CODE_LENGTH)
      Array.new(length) { ALPHABET[SecureRandom.random_number(ALPHABET.size)] }.join
    end
  end
end
