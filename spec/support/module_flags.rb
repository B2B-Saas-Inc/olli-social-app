# frozen_string_literal: true

# PostHog's answer for specs of endpoints behind a module flag. FeatureFlagService
# still applies the workspace's local overrides on top of it.
RSpec.shared_context "with every module on" do
  before do
    flags = Api::V1::PlanFeaturesController::MODULE_FLAGS.index_with(true)
    allow(FeatureFlagService).to receive(:evaluate).and_return(flags)
  end
end
