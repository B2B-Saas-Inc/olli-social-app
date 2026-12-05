# frozen_string_literal: true

# GET /onboarding used to record an active integration as "connect_integration",
# which is not a step. The real step, integration_connected, stayed unticked and
# the extra key counted toward progress_percentage.
#
# A ticked stray key is moved to integration_connected, and the row is marked
# complete if that was all it was waiting for. Only rows holding the stray key
# are touched, so running this again changes nothing.
class RemoveStrayConnectIntegrationOnboardingStep < ActiveRecord::Migration[8.0]
  CLEANED_STEPS = <<~SQL.squish
    CASE
      WHEN steps -> 'connect_integration' = 'true'::jsonb
        THEN jsonb_set(steps - 'connect_integration', '{integration_connected}', 'true'::jsonb)
      ELSE steps - 'connect_integration'
    END
  SQL

  def up
    say_with_time "Removing the stray connect_integration onboarding step" do
      exec_update(<<~SQL.squish)
        UPDATE onboarding_states
        SET steps = #{CLEANED_STEPS},
            completed_at = COALESCE(
              completed_at,
              CASE
                WHEN (#{CLEANED_STEPS}) <> '{}'::jsonb
                  AND NOT EXISTS (SELECT 1 FROM jsonb_each(#{CLEANED_STEPS}) AS step WHERE step.value <> 'true'::jsonb)
                THEN now() AT TIME ZONE 'utc'
              END
            ),
            updated_at = now() AT TIME ZONE 'utc'
        WHERE jsonb_typeof(steps) = 'object' AND steps ? 'connect_integration'
      SQL
    end
  end

  def down
    # Nothing to restore: the removed key was never a step.
  end
end
