# WorkspacePolicy Test Suite Design

**Date:** 2026-02-28

## Context

`WorkspacePolicy` had a bug where `update?` always returned false because `ApplicationPolicy#workspace` resolves the workspace via `record.workspace`, but when the record *is* a `Workspace`, that method doesn't exist. Fix: override `workspace` in `WorkspacePolicy` to return `record` directly.

This design covers the test suite to verify that fix and document all permission boundaries.

## Files

```
spec/
  spec_helper.rb
  rails_helper.rb
  support/
    factory_bot.rb
    database_cleaner.rb
    shoulda_matchers.rb
  factories/
    users.rb
    workspaces.rb
    workspace_memberships.rb
  policies/
    workspace_policy_spec.rb
```

## Infrastructure

- **RSpec Rails** with `use_transactional_fixtures: false`
- **DatabaseCleaner** (`database_cleaner-active_record`): transactional strategy per example, truncation before suite
- **FactoryBot** syntax methods included globally
- **Shoulda Matchers** configured for Rails + ActiveRecord
- **pundit-matchers** v3 required in rails_helper; matchers available in `type: :policy` specs

## Factories

- `:user` — email/password/confirmed_at; `:superadmin` trait sets `superadmin: true`
- `:workspace` — sequential name ("Workspace N"), `association :owner`; `after(:create)` creates an `:admin/:active` membership for the owner (mirrors `WorkspaceService`)
- `:workspace_membership` — defaults to `:member/:active`; role traits `:admin`, `:member`, `:influencer`, `:vip`; status traits `:inactive`, `:pending`

## Policy Spec Contexts

| Context | index | show | create | update | destroy |
|---|---|---|---|---|---|
| owner (admin membership via factory) | ✅ | ✅ | ✅ | ✅ | ✅ |
| admin non-owner | ✅ | ✅ | ✅ | ✅ | ❌ |
| member | ✅ | ✅ | ✅ | ❌ | ❌ |
| no membership | ✅ | ❌ | ✅ | ❌ | ❌ |
| superadmin (no membership) | ✅ | ❌ | ✅ | ✅ | ✅ |
| inactive admin membership | — | ❌ | — | ❌ | ❌ |

The superadmin `show?` = ❌ documents that `member_or_above?` requires an active membership record; `superadmin` flag alone does not bypass it.
