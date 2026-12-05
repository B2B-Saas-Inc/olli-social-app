# frozen_string_literal: true

require "rails_helper"
require Rails.root.join("db/migrate/20261204233000_remove_stray_connect_integration_onboarding_step").to_s

# GET /onboarding used to record an active integration under a key that is not a
# step. The migration folds that key into integration_connected.
RSpec.describe RemoveStrayConnectIntegrationOnboardingStep do
  let(:all_done) { OnboardingState::DEFAULT_STEPS.transform_values { true } }
  let(:none_done) { OnboardingState::DEFAULT_STEPS.dup }

  def state_with(steps, **attributes)
    create(:onboarding_state, steps: steps, **attributes)
  end

  def migrate
    migration = described_class.new
    migration.verbose = false
    migration.migrate(:up)
  end

  it "moves a ticked stray key to integration_connected" do
    state = state_with(none_done.merge("connect_integration" => true))

    migrate

    expect(state.reload.steps).to eq(none_done.merge("integration_connected" => true))
    expect(state.completed_at).to be_nil
  end

  it "completes onboarding when the integration was the only step left" do
    state = state_with(all_done.merge("integration_connected" => false, "connect_integration" => true))

    migrate

    expect(state.reload.steps).to eq(all_done)
    expect(state.completed_at).to be_within(1.minute).of(Time.current)
  end

  it "keeps the completion time a row already has" do
    completed_at = 3.days.ago.change(usec: 0)
    state = state_with(all_done.merge("connect_integration" => true), completed_at: completed_at)

    migrate

    expect(state.reload.steps).to eq(all_done)
    expect(state.completed_at).to eq(completed_at)
  end

  it "drops an unticked stray key without ticking anything" do
    state = state_with(none_done.merge("connect_integration" => false))

    migrate

    expect(state.reload.steps).to eq(none_done)
    expect(state.completed_at).to be_nil
  end

  it "does not complete a row that the stray key leaves with no steps" do
    state = state_with({ "connect_integration" => false })

    migrate

    expect(state.reload.steps).to eq({})
    expect(state.completed_at).to be_nil
  end

  it "leaves rows without the stray key alone" do
    state = state_with(all_done, updated_at: 3.days.ago)

    expect { migrate }.not_to(change { state.reload.attributes })
  end
end
