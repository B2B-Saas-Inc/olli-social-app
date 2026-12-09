# frozen_string_literal: true

module BioPages
  # What a workspace's plan allows on Link in bio. Everything basic is on every
  # plan; the limits and the Team extras come from PlanFeatureService.
  module Access
    SCHEDULING_MESSAGE = "Scheduled and expiring links need the Team plan. Upgrade in Billing to use them."
    DOMAIN_MESSAGE = "Your own domain for Link in bio needs the Team plan. Upgrade in Billing to add one."
    LIMIT_MESSAGE = "This page is at its limit of %<limit>d links. Remove one or upgrade in Billing for more."

    class PlanRequiredError < StandardError
      def initialize(msg = SCHEDULING_MESSAGE)
        super
      end
    end

    def self.features(workspace)
      PlanFeatureService.new(workspace).features
    end

    def self.scheduling?(workspace)
      features(workspace)[:bio_scheduling] == true
    end

    # nil means no limit.
    def self.link_limit(workspace)
      features(workspace)[:max_bio_links]
    end

    # How many days of analytics the app shows; nil means all it keeps.
    def self.analytics_days(workspace)
      features(workspace)[:bio_analytics_days]
    end

    # Free pages end with "Made with Olli Social", removed by the same plan
    # feature that removes the sign-off from Free posts.
    def self.footer_required?(workspace)
      Social::Signoff.required?(workspace)
    end

    def self.custom_domain?(workspace)
      ShortLinks::DomainAccess.allowed?(workspace)
    end
  end
end
