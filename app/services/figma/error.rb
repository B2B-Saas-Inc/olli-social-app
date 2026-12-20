# frozen_string_literal: true

module Figma
  # A Figma failure whose message is written for the person: it is shown on the
  # template that could not be imported.
  class Error < StandardError; end
end
