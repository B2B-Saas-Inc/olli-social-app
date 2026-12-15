# frozen_string_literal: true

module ShortLinks
  # Changes a workspace's short-link settings: shorten_by_default, domain_id
  # (nil for Olli's domain) and utm: { <parameter> => { value:, override: } }.
  # Used by ShortLinkSettingsController and the avatar, so both check the plan
  # and the values in the same way. The caller checks that the user is an admin.
  class SettingsUpdate
    Result = Data.define(:status, :message, :details) do
      def ok? = status == :ok
    end

    def initialize(workspace)
      @workspace = workspace
    end

    # given: a Hash with any of "shorten_by_default", "domain_id" and "utm".
    # @return [Result] status is :ok, :plan_required or :invalid
    def call(given)
      given = given.to_h.stringify_keys
      settings = @workspace.settings.to_h.deep_dup
      short_links = settings["short_links"].is_a?(Hash) ? settings["short_links"] : {}

      short_links["shorten_by_default"] = ActiveModel::Type::Boolean.new.cast(given["shorten_by_default"]) if given.key?("shorten_by_default")
      if given.key?("domain_id")
        id = given["domain_id"].presence
        return failure(:plan_required, DomainAccess::MESSAGE) if id && !DomainAccess.allowed?(@workspace)
        if id && !@workspace.short_link_domains.purpose_short_links.status_active.exists?(id: id)
          return failure(:invalid,
                         "That domain isn't ready yet.")
        end

        short_links["domain_id"] = id
      end
      if given.key?("utm")
        utm = given["utm"]
        utm = utm.to_unsafe_h if utm.respond_to?(:to_unsafe_h)
        utm = utm.deep_stringify_keys if utm.is_a?(Hash)
        problems = Utm.errors(utm)
        return failure(:invalid, problems.first, problems) if problems.any?

        settings["utm"] = Utm.normalize(Utm.normalize(settings["utm"]).merge(utm.transform_values do |own|
          { "value" => own["value"].to_s, "override" => ActiveModel::Type::Boolean.new.cast(own["override"]) == true }
        end))
      end

      settings["short_links"] = short_links
      @workspace.update!(settings: settings)
      Result.new(status: :ok, message: nil, details: nil)
    end

    private

    def failure(status, message, details = nil)
      Result.new(status: status, message: message, details: details)
    end
  end
end
