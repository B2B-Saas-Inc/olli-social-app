# WorkspacePolicy Test Suite Implementation Plan

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Bootstrap the RSpec test infrastructure and write a complete policy spec for `WorkspacePolicy` covering all six permission scenarios.

**Architecture:** Minimal RSpec + FactoryBot + pundit-matchers setup with DatabaseCleaner transactional strategy. All factories mirror production service behavior (workspace factory auto-creates owner's admin membership). Policy spec uses `permit_action` / `forbid_action` matchers from pundit-matchers v3.

**Tech Stack:** rspec-rails 7.1, factory_bot_rails 6.4, pundit-matchers 3.1, database_cleaner-active_record 2.2, shoulda-matchers 6.4

---

### Task 1: Initialize RSpec

**Files:**
- Create: `spec/spec_helper.rb`, `spec/rails_helper.rb`, `.rspec` (via generator)

**Step 1: Run the RSpec Rails generator**

```bash
eval "$(rbenv init - zsh)" && bundle exec rails generate rspec:install
```

Expected output:
```
create  .rspec
create  spec
create  spec/spec_helper.rb
create  spec/rails_helper.rb
```

**Step 2: Replace `.rspec` content**

Replace the generated `.rspec` with:

```
--require spec_helper
--color
--format documentation
```

**Step 3: Verify spec_helper.rb was created**

```bash
head -5 spec/spec_helper.rb
```

Expected: first line is `# frozen_string_literal: true` or RSpec.configure block.

---

### Task 2: Configure rails_helper.rb

**Files:**
- Modify: `spec/rails_helper.rb`

**Step 1: Replace the generated rails_helper.rb entirely**

```ruby
# frozen_string_literal: true

ENV["RAILS_ENV"] ||= "test"
require "spec_helper"
require File.expand_path("../config/environment", __dir__)
require "rspec/rails"
require "pundit/matchers"

Dir[Rails.root.join("spec/support/**/*.rb")].sort.each { |f| require f }

begin
  ActiveRecord::Migration.maintain_test_schema!
rescue ActiveRecord::PendingMigrationError => e
  abort e.to_s.strip
end

RSpec.configure do |config|
  config.fixture_paths = ["#{::Rails.root}/spec/fixtures"]
  config.use_transactional_fixtures = false
  config.infer_spec_type_from_file_location!
  config.filter_rails_from_backtrace!
end
```

**Step 2: Verify it loads**

```bash
eval "$(rbenv init - zsh)" && bundle exec rspec --dry-run 2>&1 | head -5
```

Expected: no load errors, output like `0 examples` or dry-run output.

---

### Task 3: Create support files

**Files:**
- Create: `spec/support/factory_bot.rb`
- Create: `spec/support/database_cleaner.rb`
- Create: `spec/support/shoulda_matchers.rb`

**Step 1: Create `spec/support/factory_bot.rb`**

```ruby
# frozen_string_literal: true

RSpec.configure do |config|
  config.include FactoryBot::Syntax::Methods
end
```

**Step 2: Create `spec/support/database_cleaner.rb`**

```ruby
# frozen_string_literal: true

RSpec.configure do |config|
  config.before(:suite) do
    DatabaseCleaner.strategy = :transaction
    DatabaseCleaner.clean_with(:truncation)
  end

  config.around(:each) do |example|
    DatabaseCleaner.cleaning do
      example.run
    end
  end
end
```

**Step 3: Create `spec/support/shoulda_matchers.rb`**

```ruby
# frozen_string_literal: true

Shoulda::Matchers.configure do |config|
  config.integrate do |with|
    with.test_framework :rspec
    with.library :rails
  end
end
```

**Step 4: Verify support files load cleanly**

```bash
eval "$(rbenv init - zsh)" && bundle exec rspec --dry-run 2>&1 | head -10
```

Expected: no errors, `0 examples`.

---

### Task 4: Create User factory

**Files:**
- Create: `spec/factories/users.rb`

**Step 1: Create `spec/factories/users.rb`**

```ruby
# frozen_string_literal: true

FactoryBot.define do
  factory :user do
    sequence(:email) { |n| "user#{n}@example.com" }
    password { "password123!" }
    password_confirmation { "password123!" }
    display_name { "Test User" }
    confirmed_at { Time.current }

    trait :superadmin do
      superadmin { true }
    end
  end
end
```

**Step 2: Verify factory builds a valid user**

```bash
eval "$(rbenv init - zsh)" && bundle exec rails runner "require 'factory_bot_rails'; include FactoryBot::Syntax::Methods; FactoryBot.find_definitions; u = build(:user); puts u.valid?; puts u.errors.full_messages"
```

Expected: `true` with no error messages.

---

### Task 5: Create Workspace and WorkspaceMembership factories

**Files:**
- Create: `spec/factories/workspaces.rb`
- Create: `spec/factories/workspace_memberships.rb`

**Step 1: Create `spec/factories/workspace_memberships.rb`**

```ruby
# frozen_string_literal: true

FactoryBot.define do
  factory :workspace_membership do
    association :user
    association :workspace, strategy: :build
    role { :member }
    status { :active }

    trait :admin do
      role { :admin }
    end

    trait :member do
      role { :member }
    end

    trait :influencer do
      role { :influencer }
    end

    trait :vip do
      role { :vip }
    end

    trait :inactive do
      status { :inactive }
    end

    trait :pending do
      status { :pending }
    end
  end
end
```

**Step 2: Create `spec/factories/workspaces.rb`**

Note: `after(:create)` mirrors what `WorkspaceService.create_workspace` does in production — the owner always gets an admin membership.

```ruby
# frozen_string_literal: true

FactoryBot.define do
  factory :workspace do
    sequence(:name) { |n| "Workspace #{n}" }
    association :owner, factory: :user

    after(:create) do |workspace|
      create(:workspace_membership,
             user: workspace.owner,
             workspace: workspace,
             role: :admin,
             status: :active)
    end
  end
end
```

**Step 3: Verify workspace factory creates workspace + owner membership**

```bash
eval "$(rbenv init - zsh)" && bundle exec rails runner "
require 'factory_bot_rails'
FactoryBot.find_definitions
include FactoryBot::Syntax::Methods
ws = create(:workspace)
puts ws.name
puts ws.owner.email
puts ws.workspace_memberships.count
puts ws.workspace_memberships.first.role
"
```

Expected output:
```
Workspace 1
user1@example.com
1
admin
```

---

### Task 6: Write workspace_policy_spec.rb

**Files:**
- Create: `spec/policies/workspace_policy_spec.rb`

**Step 1: Create the spec**

```ruby
# frozen_string_literal: true

RSpec.describe WorkspacePolicy, type: :policy do
  subject { described_class.new(user, workspace) }

  let(:workspace) { create(:workspace) }

  # index? and create? are always true regardless of membership
  context "when user has no workspace membership" do
    let(:user) { create(:user) }

    it { is_expected.to permit_action(:index) }
    it { is_expected.not_to permit_action(:show) }
    it { is_expected.to permit_action(:create) }
    it { is_expected.not_to permit_action(:update) }
    it { is_expected.not_to permit_action(:destroy) }
  end

  context "when user is a workspace member" do
    let(:user) { create(:user) }

    before { create(:workspace_membership, user: user, workspace: workspace, role: :member, status: :active) }

    it { is_expected.to permit_action(:index) }
    it { is_expected.to permit_action(:show) }
    it { is_expected.to permit_action(:create) }
    it { is_expected.not_to permit_action(:update) }
    it { is_expected.not_to permit_action(:destroy) }
  end

  context "when user is a workspace admin (not the owner)" do
    let(:user) { create(:user) }

    before { create(:workspace_membership, user: user, workspace: workspace, role: :admin, status: :active) }

    it { is_expected.to permit_action(:index) }
    it { is_expected.to permit_action(:show) }
    it { is_expected.to permit_action(:create) }
    it { is_expected.to permit_action(:update) }
    it { is_expected.not_to permit_action(:destroy) }
  end

  context "when user is the workspace owner" do
    # workspace factory auto-creates an admin membership for the owner
    let(:user) { workspace.owner }

    it { is_expected.to permit_action(:index) }
    it { is_expected.to permit_action(:show) }
    it { is_expected.to permit_action(:create) }
    it { is_expected.to permit_action(:update) }
    it { is_expected.to permit_action(:destroy) }
  end

  context "when user is a superadmin without workspace membership" do
    let(:user) { create(:user, :superadmin) }

    it { is_expected.to permit_action(:index) }
    # show? calls member_or_above? which requires an active membership record
    it { is_expected.not_to permit_action(:show) }
    it { is_expected.to permit_action(:create) }
    it { is_expected.to permit_action(:update) }
    it { is_expected.to permit_action(:destroy) }
  end

  context "when user has an inactive admin membership" do
    let(:user) { create(:user) }

    before { create(:workspace_membership, user: user, workspace: workspace, role: :admin, status: :inactive) }

    it { is_expected.not_to permit_action(:show) }
    it { is_expected.not_to permit_action(:update) }
    it { is_expected.not_to permit_action(:destroy) }
  end
end
```

---

### Task 7: Run tests and verify all pass

**Step 1: Run the policy spec**

```bash
eval "$(rbenv init - zsh)" && bundle exec rspec spec/policies/workspace_policy_spec.rb --format documentation 2>&1
```

Expected: all examples green, 0 failures.

**Step 2: If any test fails, check which context**

Common issues:
- `NameError: uninitialized constant WorkspaceSerializer` — serializer not loaded; check `config/application.rb` eager loading
- `ActiveRecord::RecordInvalid` on workspace factory — name parameterizes to an invalid slug; check `generate_slug` callback
- `Pundit::NotAuthorizedError` raised instead of returning false — policy is calling `authorize` somewhere, not expected in unit tests

**Step 3: Commit**

```bash
git add spec/ .rspec
git commit -m "test: add RSpec infrastructure and WorkspacePolicy spec"
```

---

## Permission Matrix Reference

| Context | index | show | create | update | destroy |
|---|---|---|---|---|---|
| no membership | ✅ | ❌ | ✅ | ❌ | ❌ |
| member | ✅ | ✅ | ✅ | ❌ | ❌ |
| admin (non-owner) | ✅ | ✅ | ✅ | ✅ | ❌ |
| owner | ✅ | ✅ | ✅ | ✅ | ✅ |
| superadmin (no membership) | ✅ | ❌ | ✅ | ✅ | ✅ |
| inactive admin | — | ❌ | — | ❌ | ❌ |
