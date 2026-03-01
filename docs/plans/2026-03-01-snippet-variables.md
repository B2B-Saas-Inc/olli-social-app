# Snippet Variables Implementation Plan

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Extract `{{ variableName }}` placeholders from campaign messaging snippets and return them alongside the snippet text in the API response, so the frontend can prompt users to fill them in before composing a post.

**Architecture:** Add a `SNIPPET_VAR_REGEX` constant and `extract_variables` class method to `Campaign`. Override the `messaging_snippets` attribute in `CampaignSerializer` to enrich each snippet hash with a `variables` array. No migrations, no new endpoints — purely a read-side change.

**Tech Stack:** Ruby/Rails 8, jsonapi-serializer, RSpec

---

### Task 1: Add `extract_variables` to the Campaign model

**Files:**
- Modify: `app/models/campaign.rb`
- Test: `spec/models/campaign_spec.rb`

**Step 1: Write the failing test**

Open `spec/models/campaign_spec.rb` and add inside `describe Campaign`:

```ruby
describe '.extract_variables' do
  it 'returns unique variable names from a string with {{ }} tokens' do
    expect(Campaign.extract_variables('Hey {{firstName}}, from {{company}}'))
      .to eq(['firstName', 'company'])
  end

  it 'handles whitespace inside braces' do
    expect(Campaign.extract_variables('Hello {{ name }}')).to eq(['name'])
  end

  it 'deduplicates repeated variables' do
    expect(Campaign.extract_variables('{{x}} and {{x}}')).to eq(['x'])
  end

  it 'returns empty array when no variables present' do
    expect(Campaign.extract_variables('No variables here')).to eq([])
  end

  it 'returns empty array for nil input' do
    expect(Campaign.extract_variables(nil)).to eq([])
  end
end
```

**Step 2: Run the test to verify it fails**

```bash
bundle exec rspec spec/models/campaign_spec.rb -e 'extract_variables' --format documentation
```

Expected: FAIL with `NoMethodError: undefined method 'extract_variables' for Campaign:Class`

**Step 3: Add the constant and method to Campaign**

In `app/models/campaign.rb`, add before the `belongs_to` lines:

```ruby
SNIPPET_VAR_REGEX = /\{\{\s*(\w+)\s*\}\}/

def self.extract_variables(text)
  text.to_s.scan(SNIPPET_VAR_REGEX).flatten.uniq
end
```

**Step 4: Run the tests to verify they pass**

```bash
bundle exec rspec spec/models/campaign_spec.rb -e 'extract_variables' --format documentation
```

Expected: 5 examples, 0 failures

**Step 5: Commit**

```bash
git add app/models/campaign.rb spec/models/campaign_spec.rb
git commit -m "feat: add Campaign.extract_variables for {{ }} snippet tokens"
```

---

### Task 2: Enrich `messaging_snippets` in the serializer

**Files:**
- Modify: `app/serializers/campaign_serializer.rb`
- Test: `spec/serializers/campaign_serializer_spec.rb` (create if missing)

**Step 1: Write the failing test**

Create `spec/serializers/campaign_serializer_spec.rb`:

```ruby
# frozen_string_literal: true

require 'rails_helper'

RSpec.describe CampaignSerializer do
  let(:workspace) { create(:workspace) }
  let(:user)      { create(:user) }

  let(:campaign) do
    create(:campaign,
      workspace: workspace,
      created_by_id: user.id,
      messaging_snippets: [
        { "text" => "Hey {{firstName}}, I noticed you work at {{company}}." },
        { "text" => "No variables here." },
        { "text" => "Repeated: {{name}} and {{name}} again." }
      ]
    )
  end

  subject(:serialized) do
    JSONAPI::Serializer.serialize(campaign, include: [])
      .dig(:data, :attributes, :messaging_snippets)
  end

  it 'includes variables extracted from each snippet' do
    expect(serialized[0]).to eq(
      "text"      => "Hey {{firstName}}, I noticed you work at {{company}}.",
      "variables" => ["firstName", "company"]
    )
  end

  it 'returns an empty variables array when snippet has no {{ }} tokens' do
    expect(serialized[1]).to eq(
      "text"      => "No variables here.",
      "variables" => []
    )
  end

  it 'deduplicates repeated variable names' do
    expect(serialized[2]).to eq(
      "text"      => "Repeated: {{name}} and {{name}} again.",
      "variables" => ["name"]
    )
  end
end
```

**Step 2: Run the test to verify it fails**

```bash
bundle exec rspec spec/serializers/campaign_serializer_spec.rb --format documentation
```

Expected: FAIL — the serialized snippets lack the `"variables"` key.

**Step 3: Override the attribute in the serializer**

In `app/serializers/campaign_serializer.rb`, replace the `:messaging_snippets` entry in the top-level `attributes` list with a custom block. Change:

```ruby
attributes :title, :description, :purpose, :status,
           :campaign_length_type, :campaign_duration_days,
           :messaging_snippets, :platforms, :tags,
           :start_date, :end_date, :created_at, :updated_at
```

To:

```ruby
attributes :title, :description, :purpose, :status,
           :campaign_length_type, :campaign_duration_days,
           :platforms, :tags,
           :start_date, :end_date, :created_at, :updated_at

attribute :messaging_snippets do |campaign|
  Array(campaign.messaging_snippets).map do |snippet|
    text = snippet["text"].to_s
    { "text" => text, "variables" => Campaign.extract_variables(text) }
  end
end
```

**Step 4: Run the tests to verify they pass**

```bash
bundle exec rspec spec/serializers/campaign_serializer_spec.rb --format documentation
```

Expected: 3 examples, 0 failures

**Step 5: Run the full test suite to catch regressions**

```bash
bundle exec rspec spec/models/campaign_spec.rb spec/serializers/campaign_serializer_spec.rb spec/requests/ --format progress
```

Expected: all pass

**Step 6: Commit**

```bash
git add app/serializers/campaign_serializer.rb spec/serializers/campaign_serializer_spec.rb
git commit -m "feat: enrich messaging_snippets with extracted variable names in serializer"
```

---

### Task 3: Verify via the running API (manual smoke test)

**Step 1: Start the server**

```bash
rails server -p 3000
```

**Step 2: Log in and fetch a campaign**

```bash
# Get a JWT token
TOKEN=$(curl -s -X POST http://localhost:3000/api/v1/auth/sign_in \
  -H "Content-Type: application/json" \
  -d '{"user":{"email":"admin@olli.social","password":"password123!"}}' \
  | jq -r '.data.attributes.token // .token')

# Fetch campaigns (replace WORKSPACE_ID with actual slug or UUID)
curl -s http://localhost:3000/api/v1/workspaces/olli-demo/campaigns \
  -H "Authorization: Bearer $TOKEN" | jq '.data[0].attributes.messaging_snippets'
```

**Expected output shape:**

```json
[
  {
    "text": "Hey {{firstName}}, ...",
    "variables": ["firstName"]
  }
]
```

If snippets don't have `{{ }}` yet, update one via PATCH to add them and re-fetch.
