# frozen_string_literal: true

FactoryBot.define do
  factory :admin_audit_log do
    association :admin, factory: :user
    action { "update_workspace" }
    resource_type { "Workspace" }
    resource_id { 1 }
    metadata { {} }
  end
end
