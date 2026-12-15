# frozen_string_literal: true

module BioPages
  # Route constraint: the root of a workspace domain whose workspace has a page.
  module RootConstraint
    def self.matches?(request)
      Hosts.custom.include?(request.host.to_s.downcase)
    end
  end
end
