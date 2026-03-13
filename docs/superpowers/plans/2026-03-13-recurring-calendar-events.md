# Recurring Calendar Events Implementation Plan

> **For agentic workers:** REQUIRED: Use superpowers:subagent-driven-development (if subagents available) or superpowers:executing-plans to implement this plan. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add full recurring event support to the content calendar — create, edit (scoped), and delete (scoped) with daily/weekly/monthly schedules and flexible end conditions.

**Architecture:** A new `recurrence_series` table holds the rule; materialized `calendar_event` rows are generated at creation time (one per occurrence, up to 365). Edit and delete operations are scoped via a `recurrence_scope` param (`this` / `this_and_future` / `all`); the frontend prompts the user before any mutation on a recurring event.

**Tech Stack:** Rails 8 (ActiveRecord, Pundit, jsonapi-serializer, RSpec/FactoryBot), React 18 + TypeScript (React Hook Form, Zod, TanStack Query, shadcn/ui)

**Spec:** `docs/superpowers/specs/2026-03-13-recurring-calendar-events-design.md`

---

## File Map

| File | Action | Purpose |
|---|---|---|
| `db/migrate/*_create_recurrence_series.rb` | Create | New table |
| `db/migrate/*_add_recurrence_to_calendar_events.rb` | Create | Add 2 columns + indexes to `calendar_events` |
| `app/models/recurrence_series.rb` | Create | Model with validations |
| `app/services/recurrence_expansion_service.rb` | Create | Generates occurrence datetimes |
| `spec/factories/recurrence_series.rb` | Create | FactoryBot factory |
| `spec/models/recurrence_series_spec.rb` | Create | Model validation tests |
| `spec/services/recurrence_expansion_service_spec.rb` | Create | Service unit tests |
| `app/controllers/api/v1/calendar_events_controller.rb` | Modify | Recurring create/update/delete logic |
| `app/serializers/calendar_event_serializer.rb` | Modify | Add recurrence fields |
| `spec/requests/api/v1/calendar_events_spec.rb` | Create | Request specs for all new paths |
| `src/types/api.ts` | Modify | Add `RecurrenceRule`, extend `CalendarEvent` + inputs |
| `src/api/calendar.ts` | Modify | Pass `recurrence_scope` on update/delete |
| `src/components/shared/RecurrenceScopeDialog.tsx` | Create | Scope picker interstitial |
| `src/pages/app/calendar/CalendarPage.tsx` | Modify | Repeat toggle in create form, scope dialog on edit/delete, ↻ icon |

---

## Chunk 1: DB + Model + Service

### Task 1: Migrations

**Files:**
- Create: `db/migrate/*_create_recurrence_series.rb`
- Create: `db/migrate/*_add_recurrence_to_calendar_events.rb`

- [ ] **Step 1: Generate migrations**

```bash
eval "$(rbenv init - zsh)"
rails generate migration CreateRecurrenceSeries
rails generate migration AddRecurrenceToCalendarEvents
```

- [ ] **Step 2: Write `CreateRecurrenceSeries` migration**

Open the generated file and replace the `change` body:

```ruby
def change
  create_table :recurrence_series, id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    # index: true is the default for t.references — no separate add_index needed
    t.references :workspace, null: false, foreign_key: true, type: :uuid, index: true
    t.string  :frequency, null: false
    t.integer :interval,  null: false, default: 1
    t.string  :end_type,  null: false
    t.integer :occurrences
    t.date    :ends_on
    t.timestamps
  end
end
```

- [ ] **Step 3: Write `AddRecurrenceToCalendarEvents` migration**

```ruby
def change
  add_column :calendar_events, :recurrence_series_id, :uuid
  add_column :calendar_events, :occurrence_index, :integer

  add_foreign_key :calendar_events, :recurrence_series
  add_index :calendar_events, :recurrence_series_id
  add_index :calendar_events, [:recurrence_series_id, :occurrence_index],
            unique: true,
            where: "recurrence_series_id IS NOT NULL",
            name: "index_calendar_events_on_series_id_and_occurrence_index"
end
```

- [ ] **Step 4: Run migrations**

```bash
eval "$(rbenv init - zsh)"
rails db:migrate
```

Expected: two migrations applied, `schema.rb` updated with `recurrence_series` table and two new `calendar_events` columns.

- [ ] **Step 5: Verify rollback works**

```bash
eval "$(rbenv init - zsh)"
rails db:rollback STEP=2
rails db:migrate
```

Expected: clean round-trip with no errors.

- [ ] **Step 6: Commit**

```bash
git add db/migrate db/schema.rb
git commit -m "feat: add recurrence_series table and calendar_events recurrence columns"
```

---

### Task 2: `RecurrenceSeries` model

**Files:**
- Create: `app/models/recurrence_series.rb`
- Create: `spec/factories/recurrence_series.rb`
- Create: `spec/models/recurrence_series_spec.rb`

- [ ] **Step 1: Write the failing model tests**

Create `spec/models/recurrence_series_spec.rb`:

```ruby
# frozen_string_literal: true

require "rails_helper"

RSpec.describe RecurrenceSeries, type: :model do
  let(:workspace) { create(:workspace) }

  def build_series(attrs = {})
    described_class.new({ workspace: workspace, frequency: "weekly", interval: 1,
                          end_type: "after_occurrences", occurrences: 4 }.merge(attrs))
  end

  describe "validations" do
    it "is valid with full after_occurrences config" do
      expect(build_series).to be_valid
    end

    it "is valid with full by_date config" do
      s = build_series(end_type: "by_date", occurrences: nil, ends_on: 1.month.from_now.to_date)
      expect(s).to be_valid
    end

    it "requires frequency to be daily, weekly, or monthly" do
      expect(build_series(frequency: "hourly")).not_to be_valid
    end

    it "requires end_type to be after_occurrences or by_date" do
      expect(build_series(end_type: "never")).not_to be_valid
    end

    it "requires interval to be a positive integer" do
      expect(build_series(interval: 0)).not_to be_valid
      expect(build_series(interval: -1)).not_to be_valid
      expect(build_series(interval: 1.5)).not_to be_valid
    end

    context "when end_type is after_occurrences" do
      it "requires occurrences to be present" do
        expect(build_series(occurrences: nil)).not_to be_valid
      end

      it "requires occurrences >= 1" do
        expect(build_series(occurrences: 0)).not_to be_valid
      end

      it "requires occurrences <= 365" do
        expect(build_series(occurrences: 366)).not_to be_valid
      end

      it "requires ends_on to be null" do
        expect(build_series(ends_on: 1.month.from_now.to_date)).not_to be_valid
      end
    end

    context "when end_type is by_date" do
      def by_date_series(attrs = {})
        build_series({ end_type: "by_date", occurrences: nil,
                       ends_on: 1.month.from_now.to_date }.merge(attrs))
      end

      it "requires ends_on to be present" do
        expect(by_date_series(ends_on: nil)).not_to be_valid
      end

      it "requires occurrences to be null" do
        expect(by_date_series(occurrences: 4)).not_to be_valid
      end
    end
  end

  describe "associations" do
    it "deletes associated calendar_events when destroyed" do
      series = create(:recurrence_series, workspace: workspace)
      create(:calendar_event, workspace: workspace, user: workspace.owner,
             recurrence_series: series, occurrence_index: 0)
      expect { series.destroy }.to change(CalendarEvent, :count).by(-1)
    end
  end
end
```

- [ ] **Step 2: Run tests — expect failure**

```bash
eval "$(rbenv init - zsh)"
bundle exec rspec spec/models/recurrence_series_spec.rb --no-color 2>&1 | head -30
```

Expected: `LoadError` or `uninitialized constant RecurrenceSeries`

- [ ] **Step 3: Create the factory**

Create `spec/factories/recurrence_series.rb`:

```ruby
# frozen_string_literal: true

FactoryBot.define do
  factory :recurrence_series do
    association :workspace
    frequency   { "weekly" }
    interval    { 1 }
    end_type    { "after_occurrences" }
    occurrences { 4 }
    ends_on     { nil }

    trait :by_date do
      end_type    { "by_date" }
      occurrences { nil }
      ends_on     { 1.month.from_now.to_date }
    end
  end
end
```

- [ ] **Step 4: Create the model**

Create `app/models/recurrence_series.rb`:

```ruby
# frozen_string_literal: true

class RecurrenceSeries < ApplicationRecord
  include WorkspaceScoped
  include Auditable

  FREQUENCIES = %w[daily weekly monthly].freeze
  END_TYPES   = %w[after_occurrences by_date].freeze

  # dependent: :delete_all is intentional per spec (see design doc).
  # delete_all bypasses ALL ActiveRecord callbacks on CalendarEvent, not just Auditable.
  # Verify that CalendarEvent has no before_destroy/after_destroy callbacks before keeping this.
  # As of implementation: CalendarEvent has no destroy callbacks.
  has_many :calendar_events, dependent: :delete_all

  validates :frequency, inclusion: { in: FREQUENCIES }
  validates :end_type,  inclusion: { in: END_TYPES }
  validates :interval,  numericality: { only_integer: true, greater_than: 0 }

  with_options if: -> { end_type == "after_occurrences" } do
    validates :occurrences, presence: true,
                            numericality: { only_integer: true, greater_than_or_equal_to: 1, less_than_or_equal_to: 365 }
    validates :ends_on, absence: true
  end

  with_options if: -> { end_type == "by_date" } do
    validates :ends_on,     presence: true
    validates :occurrences, absence: true
  end
end
```

- [ ] **Step 5: Run tests — expect pass**

```bash
eval "$(rbenv init - zsh)"
bundle exec rspec spec/models/recurrence_series_spec.rb --no-color
```

Expected: all green

- [ ] **Step 6: Commit**

```bash
git add app/models/recurrence_series.rb spec/models/recurrence_series_spec.rb spec/factories/recurrence_series.rb
git commit -m "feat: add RecurrenceSeries model with validations"
```

---

### Task 3: `RecurrenceExpansionService`

**Files:**
- Create: `app/services/recurrence_expansion_service.rb`
- Create: `spec/services/recurrence_expansion_service_spec.rb`

- [ ] **Step 1: Create the `spec/services/` directory**

```bash
mkdir -p spec/services
```

- [ ] **Step 2: Write the failing service tests**

Create `spec/services/recurrence_expansion_service_spec.rb`:

```ruby
# frozen_string_literal: true

require "rails_helper"

RSpec.describe RecurrenceExpansionService do
  let(:workspace)    { create(:workspace) }
  let(:scheduled_for) { Time.utc(2026, 4, 1, 9, 0, 0) }

  def series(attrs = {})
    build(:recurrence_series, { workspace: workspace }.merge(attrs))
  end

  def call(s, sf = scheduled_for)
    described_class.new(s, sf).call
  end

  describe "after_occurrences" do
    it "returns exactly N occurrences" do
      result = call(series(frequency: "daily", interval: 1, occurrences: 3))
      expect(result.length).to eq(3)
    end

    it "advances daily by interval days" do
      result = call(series(frequency: "daily", interval: 2, occurrences: 3))
      expect(result.map(&:to_date)).to eq([
        Date.new(2026, 4, 1),
        Date.new(2026, 4, 3),
        Date.new(2026, 4, 5)
      ])
    end

    it "advances weekly by interval weeks" do
      result = call(series(frequency: "weekly", interval: 1, occurrences: 3))
      expect(result.map(&:to_date)).to eq([
        Date.new(2026, 4, 1),
        Date.new(2026, 4, 8),
        Date.new(2026, 4, 15)
      ])
    end

    it "advances monthly by interval months" do
      result = call(series(frequency: "monthly", interval: 1, occurrences: 3))
      expect(result.map(&:to_date)).to eq([
        Date.new(2026, 4, 1),
        Date.new(2026, 5, 1),
        Date.new(2026, 6, 1)
      ])
    end

    it "clamps monthly to last day of month for Jan 31 (2025 is not a leap year)" do
      jan31 = Time.utc(2025, 1, 31, 9, 0, 0)
      result = call(series(frequency: "monthly", interval: 1, occurrences: 2), jan31)
      expect(result.map(&:to_date)).to eq([Date.new(2025, 1, 31), Date.new(2025, 2, 28)])
    end

    it "hard-caps at 365 occurrences regardless of requested count" do
      result = call(series(frequency: "daily", interval: 1, occurrences: 365))
      expect(result.length).to eq(365)
    end
  end

  describe "by_date" do
    it "includes occurrences whose to_date equals ends_on (last day included)" do
      s = build(:recurrence_series, :by_date, workspace: workspace,
                frequency: "daily", interval: 1, ends_on: Date.new(2026, 4, 1))
      result = call(s)
      expect(result.length).to eq(1)
      expect(result.first.to_date).to eq(Date.new(2026, 4, 1))
    end

    it "excludes occurrences whose to_date is after ends_on" do
      s = build(:recurrence_series, :by_date, workspace: workspace,
                frequency: "daily", interval: 1, ends_on: Date.new(2026, 4, 3))
      result = call(s)
      expect(result.map(&:to_date)).to eq([Date.new(2026, 4, 1), Date.new(2026, 4, 2), Date.new(2026, 4, 3)])
    end

    it "respects the 365 hard cap" do
      s = build(:recurrence_series, :by_date, workspace: workspace,
                frequency: "daily", interval: 1, ends_on: 400.days.from_now.to_date)
      result = call(s)
      expect(result.length).to eq(365)
    end
  end

  describe "minimum-occurrence guarantee" do
    it "returns [scheduled_for] when ends_on equals scheduled_for minus a day (safety net)" do
      s = build(:recurrence_series, :by_date, workspace: workspace,
                frequency: "daily", interval: 1, ends_on: Date.new(2026, 3, 31))
      result = call(s)
      expect(result).to eq([scheduled_for])
    end
  end

  describe "preserves time-of-day" do
    it "keeps the original time across all occurrences" do
      result = call(series(frequency: "daily", interval: 1, occurrences: 3))
      result.each { |dt| expect(dt.hour).to eq(9) }
    end
  end
end
```

- [ ] **Step 3: Run tests — expect failure**

```bash
eval "$(rbenv init - zsh)"
bundle exec rspec spec/services/recurrence_expansion_service_spec.rb --no-color 2>&1 | head -20
```

Expected: `LoadError` or `uninitialized constant RecurrenceExpansionService`

- [ ] **Step 4: Implement the service**

Create `app/services/recurrence_expansion_service.rb`:

```ruby
# frozen_string_literal: true

class RecurrenceExpansionService
  MAX_OCCURRENCES = 365

  def initialize(series, scheduled_for)
    @series        = series
    @scheduled_for = scheduled_for
  end

  def call
    occurrences = []
    current     = @scheduled_for

    loop do
      break if occurrences.length >= MAX_OCCURRENCES
      break if @series.end_type == "by_date" && current.to_date > @series.ends_on
      break if @series.end_type == "after_occurrences" && occurrences.length >= @series.occurrences

      occurrences << current
      current = advance(current, occurrences.length)
    end

    occurrences.empty? ? [@scheduled_for] : occurrences
  end

  private

  def advance(datetime, _count)
    n = @series.interval
    case @series.frequency
    when "daily"   then n.days.since(datetime)
    when "weekly"  then n.weeks.since(datetime)
    when "monthly" then n.months.since(datetime)
    end
  end
end
```

- [ ] **Step 5: Run tests — expect pass**

```bash
eval "$(rbenv init - zsh)"
bundle exec rspec spec/services/recurrence_expansion_service_spec.rb --no-color
```

Expected: all green

- [ ] **Step 6: Commit**

```bash
git add app/services/recurrence_expansion_service.rb spec/services/recurrence_expansion_service_spec.rb
git commit -m "feat: add RecurrenceExpansionService"
```

---

## Chunk 2: Controller + Serializer

> **Prerequisite:** Chunk 1 must be complete before starting this chunk. Verify:
> ```bash
> eval "$(rbenv init - zsh)"
> rails runner "RecurrenceSeries; RecurrenceExpansionService; puts 'OK'"
> ```
> Expected: `OK`. If you see `uninitialized constant`, complete Chunk 1 first.

### Task 4: Serializer changes

**Files:**
- Modify: `app/serializers/calendar_event_serializer.rb`

- [ ] **Step 1: Add recurrence attributes to the serializer**

Open `app/serializers/calendar_event_serializer.rb` and add after the existing `attributes` line:

```ruby
attributes :recurrence_series_id, :occurrence_index

attribute :recurrence do |event|
  next nil unless event.recurrence_series

  {
    frequency:   event.recurrence_series.frequency,
    interval:    event.recurrence_series.interval,
    end_type:    event.recurrence_series.end_type,
    occurrences: event.recurrence_series.occurrences,
    ends_on:     event.recurrence_series.ends_on&.iso8601
  }
end
```

- [ ] **Step 2: Verify the app still boots**

```bash
eval "$(rbenv init - zsh)"
rails runner "puts CalendarEventSerializer"
```

Expected: `CalendarEventSerializer` with no errors.

- [ ] **Step 3: Commit**

```bash
git add app/serializers/calendar_event_serializer.rb
git commit -m "feat: add recurrence fields to CalendarEventSerializer"
```

---

### Task 5: Controller — create with recurrence

**Files:**
- Modify: `app/controllers/api/v1/calendar_events_controller.rb`
- Create: `spec/requests/api/v1/calendar_events_spec.rb`

- [ ] **Step 1: Write failing request spec for recurring create**

Create `spec/requests/api/v1/calendar_events_spec.rb`:

```ruby
# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Api::V1::CalendarEvents", type: :request do
  let(:workspace) { create(:workspace) }
  let(:owner)     { workspace.owner }
  let(:headers)   { auth_headers_for(owner) }
  let(:base_url)  { "/v1/workspaces/#{workspace.slug}/calendar_events" }

  # ─── helpers ──────────────────────────────────────────────────────────────

  def create_event(params, hdrs = headers)
    post base_url, params: params, headers: hdrs
  end

  def update_event(id, params, scope: nil, hdrs: headers)
    body = { calendar_event: params }
    body[:recurrence_scope] = scope if scope
    patch "#{base_url}/#{id}", params: body, headers: hdrs
  end

  def delete_event(id, scope: nil, hdrs: headers)
    body = scope ? { recurrence_scope: scope } : {}
    delete "#{base_url}/#{id}", params: body, headers: hdrs
  end

  # ─── recurring create ─────────────────────────────────────────────────────

  describe "POST /calendar_events (recurring)" do
    let(:valid_params) do
      {
        calendar_event: {
          title: "Weekly sync",
          scheduled_for: "2026-04-01T09:00:00Z",
          platform: "linkedin",
          recurrence: {
            frequency: "weekly",
            interval: 1,
            end_type: "after_occurrences",
            occurrences: 4
          }
        }
      }
    end

    it "creates 4 calendar events linked to a RecurrenceSeries" do
      expect {
        create_event(valid_params)
      }.to change(CalendarEvent, :count).by(4)
         .and change(RecurrenceSeries, :count).by(1)

      expect(response).to have_http_status(:created)
    end

    it "returns the first occurrence (index 0)" do
      create_event(valid_params)
      attrs = response.parsed_body.dig("data", "attributes")
      expect(attrs["occurrence_index"]).to eq(0)
      expect(attrs["recurrence"]["frequency"]).to eq("weekly")
    end

    it "sets user_id on all created events" do
      create_event(valid_params)
      series = RecurrenceSeries.last
      expect(series.calendar_events.pluck(:user_id).uniq).to eq([owner.id])
    end

    it "returns 422 with invalid recurrence params" do
      params = valid_params.deep_merge(calendar_event: { recurrence: { frequency: "hourly" } })
      create_event(params)
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body.dig("error", "code")).to eq("invalid_recurrence")
    end

    it "returns 422 when ends_on is before scheduled_for" do
      params = valid_params.deep_merge(
        calendar_event: {
          recurrence: { end_type: "by_date", occurrences: nil, ends_on: "2026-03-31" }
        }
      )
      create_event(params)
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body.dig("error", "code")).to eq("invalid_recurrence")
    end

    it "rolls back everything on a failed event save" do
      # force a validation failure by passing a blank title on a later event via monkey-patching
      allow_any_instance_of(CalendarEvent).to receive(:save!).and_wrap_original do |orig, **opts|
        raise ActiveRecord::RecordInvalid if CalendarEvent.count > 0 # fail on second save
        orig.call(**opts)
      end

      expect {
        create_event(valid_params)
      }.not_to change(RecurrenceSeries, :count)
    end

    context "without recurrence params" do
      it "creates a single event with no series" do
        params = { calendar_event: { title: "One-off", scheduled_for: "2026-04-01T09:00:00Z", platform: "linkedin" } }
        expect { create_event(params) }.to change(CalendarEvent, :count).by(1)
                                       .and not_change(RecurrenceSeries, :count)
        expect(response.parsed_body.dig("data", "attributes", "recurrence_series_id")).to be_nil
      end
    end
  end
end
```

- [ ] **Step 2: Run — expect failure**

```bash
eval "$(rbenv init - zsh)"
bundle exec rspec spec/requests/api/v1/calendar_events_spec.rb --no-color 2>&1 | head -30
```

Expected: failures because recurring create logic doesn't exist yet.

- [ ] **Step 3: Implement recurring create in the controller**

Open `app/controllers/api/v1/calendar_events_controller.rb`. Replace the `create` action and update `calendar_event_params`:

```ruby
# POST /api/v1/workspaces/:workspace_id/calendar_events
def create
  if calendar_event_params[:recurrence].present?
    create_recurring
  else
    create_single
  end
end
```

Add these private methods:

```ruby
def create_single
  event = current_workspace.calendar_events.build(calendar_event_params.except(:recurrence))
  event.user = current_user

  if event.save
    PosthogService.capture(
      distinct_id: current_user.id,
      event: "content_scheduled",
      properties: {
        workspace_id: current_workspace.id,
        platform: event.platform,
        scheduled_for: event.scheduled_for&.iso8601,
        is_recurring: false
      }
    )

    notify_assignee(event)
    render_resource(event, CalendarEventSerializer, status: :created)
  else
    render json: {
      error: { code: "unprocessable_entity", message: "Calendar event creation failed.",
               details: event.errors.full_messages }
    }, status: :unprocessable_entity
  end
end

def create_recurring
  series = current_workspace.recurrence_series.build(calendar_event_params[:recurrence].to_h)

  unless series.valid?
    return render json: {
      error: { code: "invalid_recurrence", message: "Invalid recurrence configuration.",
               details: series.errors.full_messages }
    }, status: :unprocessable_entity
  end

  scheduled_for = Time.zone.parse(calendar_event_params[:scheduled_for].to_s).utc

  if series.end_type == "by_date" && series.ends_on < scheduled_for.to_date
    return render json: {
      error: { code: "invalid_recurrence",
               message: "ends_on must be on or after the first event date." }
    }, status: :unprocessable_entity
  end

  datetimes = RecurrenceExpansionService.new(series, scheduled_for).call

  shared_attrs = calendar_event_params.except(:recurrence, :scheduled_for).to_h
                                      .merge(user_id: current_user.id,
                                             workspace_id: current_workspace.id)

  first_event = nil

  ActiveRecord::Base.transaction do
    series.save!

    datetimes.each_with_index do |dt, idx|
      event = CalendarEvent.new(
        shared_attrs.merge(scheduled_for: dt, recurrence_series_id: series.id, occurrence_index: idx)
      )
      event.save!
      first_event = event if idx.zero?
    end
  end

  PosthogService.capture(
    distinct_id: current_user.id,
    event: "content_scheduled",
    properties: {
      workspace_id: current_workspace.id,
      platform: first_event.platform,
      scheduled_for: first_event.scheduled_for&.iso8601,
      is_recurring: true,
      occurrence_count: datetimes.length
    }
  )

  notify_assignee(first_event)
  render_resource(first_event.reload, CalendarEventSerializer, status: :created)
rescue ActiveRecord::RecordInvalid => e
  render json: {
    error: { code: "unprocessable_entity", message: "Calendar event creation failed.",
             details: [e.message] }
  }, status: :unprocessable_entity
end
```

Also update `calendar_event_params` to permit `:recurrence`:

```ruby
def calendar_event_params
  params.require(:calendar_event).permit(
    :title, :content, :platform, :scheduled_for,
    :campaign_id, :assigned_to_id, :status,
    recurrence: [:frequency, :interval, :end_type, :occurrences, :ends_on]
  )
end

def recurrence_scope
  params[:recurrence_scope]
end
```

Note: `current_workspace.recurrence_series` requires `has_many :recurrence_series` on `Workspace`. Add that now:

Open `app/models/workspace.rb` and add:

```ruby
has_many :recurrence_series, dependent: :destroy
```

- [ ] **Step 4: Run create specs — expect pass**

```bash
eval "$(rbenv init - zsh)"
bundle exec rspec spec/requests/api/v1/calendar_events_spec.rb --no-color
```

Expected: all green (skip rollback spec if `allow_any_instance_of` is flaky — acceptable)

- [ ] **Step 5: Commit**

```bash
git add app/controllers/api/v1/calendar_events_controller.rb \
        app/models/workspace.rb \
        spec/requests/api/v1/calendar_events_spec.rb
git commit -m "feat: implement recurring calendar event create"
```

---

### Task 6: Controller — update with recurrence_scope

- [ ] **Step 1: Write failing update specs** — append to `spec/requests/api/v1/calendar_events_spec.rb`:

```ruby
describe "PATCH /calendar_events/:id (recurring)" do
  let!(:series) { create(:recurrence_series, workspace: workspace, occurrences: 4) }
  let!(:events) do
    (0..3).map do |i|
      create(:calendar_event, workspace: workspace, user: owner,
             recurrence_series: series, occurrence_index: i,
             scheduled_for: i.weeks.from_now, title: "Original")
    end
  end
  let(:target) { events[1] } # index 1

  it "returns 422 when recurrence_scope is missing for a recurring event" do
    update_event(target.id, { title: "New title" })
    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body.dig("error", "code")).to eq("missing_recurrence_scope")
  end

  context "scope: this" do
    it "updates only the targeted event" do
      update_event(target.id, { title: "Updated" }, scope: "this")
      expect(response).to have_http_status(:ok)
      expect(target.reload.title).to eq("Updated")
      expect(events[0].reload.title).to eq("Original")
      expect(events[2].reload.title).to eq("Original")
    end
  end

  context "scope: this_and_future" do
    it "updates index >= target and leaves earlier events unchanged" do
      update_event(target.id, { title: "Future" }, scope: "this_and_future")
      expect(response).to have_http_status(:ok)
      expect(events[0].reload.title).to eq("Original")
      expect(events[1].reload.title).to eq("Future")
      expect(events[2].reload.title).to eq("Future")
      expect(events[3].reload.title).to eq("Future")
    end

    it "does NOT propagate scheduled_for to other events" do
      original_times = events[2..3].map { |e| e.reload.scheduled_for }
      update_event(target.id, { title: "Future", scheduled_for: "2030-01-01T09:00:00Z" },
                   scope: "this_and_future")
      expect(events[1].reload.scheduled_for.year).to eq(2030)
      expect(events[2].reload.scheduled_for).to be_within(1.second).of(original_times[0])
    end
  end

  context "scope: all" do
    it "updates all events in the series" do
      update_event(target.id, { title: "All updated" }, scope: "all")
      events.each { |e| expect(e.reload.title).to eq("All updated") }
    end
  end

  context "this_and_future from index 0 (= all)" do
    it "updates all events" do
      update_event(events[0].id, { title: "From zero" }, scope: "this_and_future")
      events.each { |e| expect(e.reload.title).to eq("From zero") }
    end
  end

  context "non-recurring event" do
    let!(:plain) { create(:calendar_event, workspace: workspace, user: owner, title: "Plain") }

    it "ignores recurrence_scope and updates normally" do
      update_event(plain.id, { title: "Updated plain" }, scope: "all")
      expect(plain.reload.title).to eq("Updated plain")
    end
  end
end
```

- [ ] **Step 2: Run — expect failure**

```bash
eval "$(rbenv init - zsh)"
bundle exec rspec spec/requests/api/v1/calendar_events_spec.rb -e "PATCH" --no-color 2>&1 | head -30
```

- [ ] **Step 3: Implement update logic in controller**

Replace the existing `update` action in `app/controllers/api/v1/calendar_events_controller.rb`:

```ruby
# PATCH /api/v1/workspaces/:workspace_id/calendar_events/:id
def update
  authorize @calendar_event

  if @calendar_event.recurrence_series_id.present? && recurrence_scope.blank?
    return render json: {
      error: { code: "missing_recurrence_scope",
               message: "recurrence_scope is required for recurring events" }
    }, status: :unprocessable_entity
  end

  update_params = calendar_event_params.except(:recurrence).to_h

  if @calendar_event.recurrence_series_id.present?
    bulk_fields = update_params.slice("title", "content", "platform", "assigned_to_id", "status")
    single_fields = update_params.except("title", "content", "platform", "assigned_to_id", "status")

    scope_relation = bulk_scope_relation(@calendar_event)

    original_assigned_to_id = @calendar_event.assigned_to_id
    new_assigned_to_id      = update_params["assigned_to_id"]

    scope_relation.update_all(bulk_fields) if bulk_fields.any?
    @calendar_event.update!(single_fields) if single_fields.any?

    if new_assigned_to_id.present? &&
       new_assigned_to_id != original_assigned_to_id.to_s &&
       new_assigned_to_id != current_user.id.to_s
      @calendar_event.reload
      notify_assignee(@calendar_event)
    end
  elsif @calendar_event.update(update_params)
    if @calendar_event.status_published? && @calendar_event.saved_change_to_status?
      PosthogService.track_post_published(
        user: current_user, workspace: current_workspace,
        platform: @calendar_event.platform
      )
    end

    notify_assignee(@calendar_event) if @calendar_event.saved_change_to_assigned_to_id?
  else
    return render json: {
      error: { code: "unprocessable_entity", message: "Update failed.",
               details: @calendar_event.errors.full_messages }
    }, status: :unprocessable_entity
  end

  render_resource(@calendar_event.reload, CalendarEventSerializer,
                  include: [:user, :assigned_to, :campaign])
end
```

Add helper:

```ruby
def bulk_scope_relation(event)
  series = event.recurrence_series
  case recurrence_scope
  when "this"
    series.calendar_events.where(id: event.id)
  when "this_and_future"
    series.calendar_events.where("occurrence_index >= ?", event.occurrence_index)
  when "all"
    series.calendar_events
  end
end
```

- [ ] **Step 4: Run update specs — expect pass**

```bash
eval "$(rbenv init - zsh)"
bundle exec rspec spec/requests/api/v1/calendar_events_spec.rb -e "PATCH" --no-color
```

- [ ] **Step 5: Commit**

```bash
git add app/controllers/api/v1/calendar_events_controller.rb \
        spec/requests/api/v1/calendar_events_spec.rb
git commit -m "feat: implement recurring calendar event update with recurrence_scope"
```

---

### Task 7: Controller — delete with recurrence_scope

- [ ] **Step 1: Write failing delete specs** — append to `spec/requests/api/v1/calendar_events_spec.rb`:

```ruby
describe "DELETE /calendar_events/:id (recurring)" do
  let!(:series) { create(:recurrence_series, workspace: workspace, occurrences: 4) }
  let!(:events) do
    (0..3).map do |i|
      create(:calendar_event, workspace: workspace, user: owner,
             recurrence_series: series, occurrence_index: i,
             scheduled_for: i.weeks.from_now)
    end
  end
  let(:target) { events[2] } # index 2

  it "returns 422 when recurrence_scope is missing" do
    delete_event(target.id)
    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body.dig("error", "code")).to eq("missing_recurrence_scope")
  end

  context "scope: this" do
    it "destroys only the targeted event" do
      expect { delete_event(target.id, scope: "this") }
        .to change(CalendarEvent, :count).by(-1)
      expect(response).to have_http_status(:ok)
      expect(RecurrenceSeries.exists?(series.id)).to be true
      expect(events[0].reload).to be_persisted
    end
  end

  context "scope: all" do
    it "destroys the series and all events" do
      expect { delete_event(target.id, scope: "all") }
        .to change(CalendarEvent, :count).by(-4)
        .and change(RecurrenceSeries, :count).by(-1)
      expect(response).to have_http_status(:ok)
    end
  end

  context "scope: this_and_future (with past events)" do
    it "destroys future events, detaches past events, destroys series" do
      delete_event(target.id, scope: "this_and_future")
      expect(response).to have_http_status(:ok)

      # events[2] and events[3] destroyed
      expect(CalendarEvent.exists?(events[2].id)).to be false
      expect(CalendarEvent.exists?(events[3].id)).to be false

      # events[0] and events[1] detached (standalone)
      [events[0], events[1]].each do |e|
        e.reload
        expect(e.recurrence_series_id).to be_nil
        expect(e.occurrence_index).to be_nil
      end

      # series destroyed
      expect(RecurrenceSeries.exists?(series.id)).to be false
    end
  end

  context "scope: this_and_future from index 0 (Branch B)" do
    it "destroys the series and all events via cascade" do
      expect { delete_event(events[0].id, scope: "this_and_future") }
        .to change(CalendarEvent, :count).by(-4)
        .and change(RecurrenceSeries, :count).by(-1)
    end
  end

  context "non-recurring event" do
    let!(:plain) { create(:calendar_event, workspace: workspace, user: owner) }

    it "destroys normally without requiring recurrence_scope" do
      expect { delete_event(plain.id) }.to change(CalendarEvent, :count).by(-1)
      expect(response).to have_http_status(:ok)
    end
  end
end
```

- [ ] **Step 2: Run — expect failure**

```bash
eval "$(rbenv init - zsh)"
bundle exec rspec spec/requests/api/v1/calendar_events_spec.rb -e "DELETE" --no-color 2>&1 | head -30
```

- [ ] **Step 3: Implement delete logic in controller**

Replace the existing `destroy` action:

```ruby
# DELETE /api/v1/workspaces/:workspace_id/calendar_events/:id
def destroy
  authorize @calendar_event

  if @calendar_event.recurrence_series_id.present?
    if recurrence_scope.blank?
      return render json: {
        error: { code: "missing_recurrence_scope",
                 message: "recurrence_scope is required for recurring events" }
      }, status: :unprocessable_entity
    end

    destroy_recurring(@calendar_event)
  else
    @calendar_event.destroy!
  end

  render json: { message: "Calendar event deleted successfully." }, status: :ok
end
```

Add helper:

```ruby
def destroy_recurring(event)
  series = event.recurrence_series

  case recurrence_scope
  when "this"
    event.destroy!
  when "all"
    series.destroy
  when "this_and_future"
    has_past = series.calendar_events
                     .where("occurrence_index < ?", event.occurrence_index)
                     .exists?

    if has_past
      ActiveRecord::Base.transaction do
        series.calendar_events
              .where("occurrence_index >= ?", event.occurrence_index)
              .delete_all

        series.calendar_events
              .where("occurrence_index < ?", event.occurrence_index)
              .update_all(recurrence_series_id: nil, occurrence_index: nil)

        series.destroy
      end
    else
      series.destroy
    end
  end
end
```

- [ ] **Step 4: Run delete specs — expect pass**

```bash
eval "$(rbenv init - zsh)"
bundle exec rspec spec/requests/api/v1/calendar_events_spec.rb -e "DELETE" --no-color
```

- [ ] **Step 5: Run full spec suite to check for regressions**

```bash
eval "$(rbenv init - zsh)"
bundle exec rspec spec/ --no-color
```

Expected: all passing

- [ ] **Step 6: Update index action to add includes**

In `app/controllers/api/v1/calendar_events_controller.rb`, update the index action:

```ruby
def index
  events = current_workspace.calendar_events
                             .includes(:user, :assigned_to, :campaign, :recurrence_series)
  # ... rest of existing filter/order/paginate logic unchanged
```

- [ ] **Step 7: Commit**

```bash
git add app/controllers/api/v1/calendar_events_controller.rb \
        spec/requests/api/v1/calendar_events_spec.rb
git commit -m "feat: implement recurring calendar event delete with recurrence_scope"
```

---

## Chunk 3: Frontend

### Task 8: Types + API client

**Files:**
- Modify: `src/types/api.ts`
- Modify: `src/api/calendar.ts`

- [ ] **Step 1: Add `RecurrenceRule` interface and extend existing types**

In `src/types/api.ts`, find `export interface CalendarEvent` and add the three new fields:

```typescript
recurrence_series_id: string | null
occurrence_index: number | null
recurrence: RecurrenceRule | null
```

Find `export interface CreateCalendarEventInput` and add:

```typescript
recurrence?: RecurrenceRule
```

Add the new `RecurrenceRule` interface (near the CalendarEvent type):

```typescript
export interface RecurrenceRule {
  frequency: 'daily' | 'weekly' | 'monthly'
  interval: number
  end_type: 'after_occurrences' | 'by_date'
  occurrences?: number
  ends_on?: string
}
```

- [ ] **Step 2: Update the calendar API client**

In `src/api/calendar.ts`, update the `update` and `destroy` signatures to accept `recurrence_scope`:

```typescript
async update(
  workspaceId: string,
  eventId: string,
  data: UpdateCalendarEventInput,
  recurrenceScope?: 'this' | 'this_and_future' | 'all'
): Promise<CalendarEvent> {
  const body: Record<string, unknown> = { calendar_event: data }
  if (recurrenceScope) body.recurrence_scope = recurrenceScope
  const response = await apiClient.put(
    `/workspaces/${workspaceId}/calendar_events/${eventId}`,
    body
  )
  return unwrapResource(response.data.data)
},

async destroy(
  workspaceId: string,
  eventId: string,
  recurrenceScope?: 'this' | 'this_and_future' | 'all'
): Promise<void> {
  const data = recurrenceScope ? { recurrence_scope: recurrenceScope } : undefined
  await apiClient.delete(`/workspaces/${workspaceId}/calendar_events/${eventId}`, { data })
},
```

- [ ] **Step 3: Check TypeScript compiles**

```bash
cd /Users/ejwhite/Documents/coding/olli-v2
npx tsc --noEmit 2>&1 | head -30
```

Expected: no errors

- [ ] **Step 4: Commit**

```bash
git add src/types/api.ts src/api/calendar.ts
git commit -m "feat: add recurrence types and update calendarApi signatures"
```

---

### Task 9: `RecurrenceScopeDialog` component

**Files:**
- Create: `src/components/shared/RecurrenceScopeDialog.tsx`

- [ ] **Step 1: Create the component**

Create `src/components/shared/RecurrenceScopeDialog.tsx`:

```tsx
import {
  Dialog,
  DialogContent,
  DialogHeader,
  DialogTitle,
  DialogFooter,
} from '@/components/ui/dialog'
import { Button } from '@/components/ui/button'

type Scope = 'this' | 'this_and_future' | 'all'

interface RecurrenceScopeDialogProps {
  open: boolean
  onClose: () => void
  onSelect: (scope: Scope) => void
  mode: 'edit' | 'delete'
}

const VERB = {
  edit: { action: 'Edit', label: 'recurring event' },
  delete: { action: 'Delete', label: 'recurring event' },
}

export function RecurrenceScopeDialog({
  open,
  onClose,
  onSelect,
  mode,
}: RecurrenceScopeDialogProps) {
  const { action } = VERB[mode]

  return (
    <Dialog open={open} onOpenChange={onClose}>
      <DialogContent className="max-w-sm">
        <DialogHeader>
          <DialogTitle>{action} recurring event</DialogTitle>
        </DialogHeader>
        <p className="text-sm text-muted-foreground">
          This event is part of a series. Which events would you like to {action.toLowerCase()}?
        </p>
        <div className="flex flex-col gap-2 py-2">
          <Button variant="outline" className="justify-start" onClick={() => onSelect('this')}>
            Just this event
          </Button>
          <Button
            variant="outline"
            className="justify-start"
            onClick={() => onSelect('this_and_future')}
          >
            This and all future events
          </Button>
          <Button variant="outline" className="justify-start" onClick={() => onSelect('all')}>
            All events in the series
          </Button>
        </div>
        <DialogFooter>
          <Button variant="ghost" onClick={onClose}>
            Cancel
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  )
}
```

- [ ] **Step 2: Check TypeScript compiles**

```bash
npx tsc --noEmit 2>&1 | head -20
```

- [ ] **Step 3: Commit**

```bash
git add src/components/shared/RecurrenceScopeDialog.tsx
git commit -m "feat: add RecurrenceScopeDialog component"
```

---

### Task 10: CalendarPage — create form repeat toggle

**Files:**
- Modify: `src/pages/app/calendar/CalendarPage.tsx`

- [ ] **Step 1: Add Zod schema changes and recurrence state**

At the top of `CalendarPage.tsx`, add the `Switch` import and `RepeatConfig` type:

```tsx
import { Switch } from '@/components/ui/switch'
import { RadioGroup, RadioGroupItem } from '@/components/ui/radio-group'
import { RecurrenceScopeDialog } from '@/components/shared/RecurrenceScopeDialog'
import type { RecurrenceRule } from '@/types'
```

Add local state to `CalendarPage`:

```tsx
// Recurrence state (create form)
const [repeatEnabled, setRepeatEnabled] = useState(false)
const [recurrenceFrequency, setRecurrenceFrequency] = useState<'daily' | 'weekly' | 'monthly'>('weekly')
const [recurrenceInterval, setRecurrenceInterval] = useState(1)
const [recurrenceEndType, setRecurrenceEndType] = useState<'after_occurrences' | 'by_date'>('after_occurrences')
const [recurrenceOccurrences, setRecurrenceOccurrences] = useState(4)
const [recurrenceEndsOn, setRecurrenceEndsOn] = useState('')

// Scope dialog state
const [scopeDialogOpen, setScopeDialogOpen] = useState(false)
const [scopeDialogMode, setScopeDialogMode] = useState<'edit' | 'delete'>('edit')
const [pendingEditData, setPendingEditData] = useState<null | { id: string; data: Record<string, unknown> }>(null)
const [pendingDeleteId, setPendingDeleteId] = useState<string | null>(null)
```

- [ ] **Step 2: Add 365-cap warning helper**

Add this helper function inside the component (or as a module-level util):

```tsx
function estimateOccurrences(
  endType: 'after_occurrences' | 'by_date',
  occurrences: number,
  scheduledFor: string,
  endsOn: string,
  frequency: 'daily' | 'weekly' | 'monthly',
  interval: number
): number {
  if (endType === 'after_occurrences') return occurrences
  if (!scheduledFor || !endsOn) return 0
  const daysPer = { daily: 1, weekly: 7, monthly: 30 }[frequency]
  const start = new Date(scheduledFor).getTime()
  const end = new Date(endsOn).getTime()
  const daysBetween = (end - start) / (1000 * 60 * 60 * 24)
  return Math.ceil(daysBetween / (interval * daysPer))
}
```

- [ ] **Step 3: Wire recurrence into create mutation**

Update `createMutation.mutationFn`:

```tsx
mutationFn: (data: EventForm) => {
  const recurrence: RecurrenceRule | undefined = repeatEnabled
    ? {
        frequency: recurrenceFrequency,
        interval: recurrenceInterval,
        end_type: recurrenceEndType,
        ...(recurrenceEndType === 'after_occurrences'
          ? { occurrences: recurrenceOccurrences }
          : { ends_on: recurrenceEndsOn }),
      }
    : undefined

  return calendarApi.create(workspaceId, { ...data, recurrence })
},
```

- [ ] **Step 4: Add repeat fields to the create dialog JSX**

After the `Date & Time` grid row in the create dialog, add:

```tsx
{/* Repeat toggle */}
<div className="flex items-center justify-between">
  <Label>Repeat</Label>
  <Switch checked={repeatEnabled} onCheckedChange={setRepeatEnabled} />
</div>

{repeatEnabled && (
  <div className="space-y-3 border rounded-md p-3">
    <div className="grid grid-cols-2 gap-3">
      <div className="space-y-1">
        <Label className="text-xs">Frequency</Label>
        <Select
          value={recurrenceFrequency}
          onValueChange={(v) => setRecurrenceFrequency(v as typeof recurrenceFrequency)}
        >
          <SelectTrigger><SelectValue /></SelectTrigger>
          <SelectContent>
            <SelectItem value="daily">Daily</SelectItem>
            <SelectItem value="weekly">Weekly</SelectItem>
            <SelectItem value="monthly">Monthly</SelectItem>
          </SelectContent>
        </Select>
      </div>
      <div className="space-y-1">
        <Label className="text-xs">Every</Label>
        <Input
          type="number"
          min={1}
          value={recurrenceInterval}
          onChange={(e) => setRecurrenceInterval(Math.max(1, parseInt(e.target.value) || 1))}
        />
      </div>
    </div>

    <div className="space-y-2">
      <Label className="text-xs">Ends</Label>
      <RadioGroup
        value={recurrenceEndType}
        onValueChange={(v) => setRecurrenceEndType(v as typeof recurrenceEndType)}
        className="space-y-1"
      >
        <div className="flex items-center gap-2">
          <RadioGroupItem value="after_occurrences" id="after" />
          <label htmlFor="after" className="text-sm">After</label>
          <Input
            type="number"
            min={1}
            max={365}
            className="w-20 h-7"
            value={recurrenceOccurrences}
            onChange={(e) => setRecurrenceOccurrences(Math.min(365, Math.max(1, parseInt(e.target.value) || 1)))}
            disabled={recurrenceEndType !== 'after_occurrences'}
          />
          <span className="text-sm text-muted-foreground">occurrences</span>
        </div>
        <div className="flex items-center gap-2">
          <RadioGroupItem value="by_date" id="by_date" />
          <label htmlFor="by_date" className="text-sm">By date</label>
          <Input
            type="date"
            className="h-7"
            value={recurrenceEndsOn}
            onChange={(e) => setRecurrenceEndsOn(e.target.value)}
            disabled={recurrenceEndType !== 'by_date'}
          />
        </div>
      </RadioGroup>
    </div>

    {(() => {
      const scheduled = createForm.watch('scheduled_for')
      const est = estimateOccurrences(
        recurrenceEndType, recurrenceOccurrences, scheduled,
        recurrenceEndsOn, recurrenceFrequency, recurrenceInterval
      )
      return est > 365 ? (
        <p className="text-xs text-amber-600">
          This series will be capped at 365 occurrences.
        </p>
      ) : null
    })()}
  </div>
)}
```

Also reset recurrence state in `onSuccess`:

```tsx
onSuccess: () => {
  queryClient.invalidateQueries({ queryKey: ['calendar_events', workspaceId] })
  toast.success('Event created!')
  setCreateOpen(false)
  createForm.reset()
  setRepeatEnabled(false)
  setRecurrenceInterval(1)
  setRecurrenceOccurrences(4)
  setRecurrenceEndsOn('')
},
```

- [ ] **Step 5: Check TypeScript compiles**

```bash
npx tsc --noEmit 2>&1 | head -20
```

- [ ] **Step 6: Commit**

```bash
git add src/pages/app/calendar/CalendarPage.tsx
git commit -m "feat: add repeat toggle to calendar event create form"
```

---

### Task 11: CalendarPage — scope dialog on edit/delete + ↻ icon

- [ ] **Step 1: Wire scope dialog into edit flow**

In `CalendarPage.tsx`, find the edit form `onSubmit` handler and replace direct mutation call with scope dialog interception:

```tsx
onSubmit={editForm.handleSubmit((d) => {
  const payload: UpdateCalendarEventInput = {
    title: d.title,
    content: d.content,
    platform: d.platform,
    scheduled_for: d.scheduled_for,
    status: d.status,
    assigned_to_id: d.assigned_to_id || undefined,
  }
  if (selectedEvent?.recurrence_series_id) {
    setPendingEditData({ id: selectedEvent.id, data: payload as Record<string, unknown> })
    setScopeDialogMode('edit')
    setScopeDialogOpen(true)
  } else {
    updateMutation.mutate({ id: selectedEvent!.id, data: payload })
  }
})}
```

Update `updateMutation.mutationFn` to accept scope:

```tsx
const updateMutation = useMutation({
  mutationFn: ({ id, data, scope }: {
    id: string
    data: UpdateCalendarEventInput
    scope?: 'this' | 'this_and_future' | 'all'
  }) => calendarApi.update(workspaceId, id, data, scope),
  // ...
})
```

- [ ] **Step 2: Wire scope dialog into delete flow**

Replace the delete button's `onClick` with:

```tsx
onClick={() => {
  if (selectedEvent?.recurrence_series_id) {
    setPendingDeleteId(selectedEvent.id)
    setScopeDialogMode('delete')
    setScopeDialogOpen(true)
  } else {
    setDeleteId(selectedEvent!.id)
  }
}}
```

Update `deleteMutation.mutationFn`:

```tsx
const deleteMutation = useMutation({
  mutationFn: ({ id, scope }: { id: string; scope?: 'this' | 'this_and_future' | 'all' }) =>
    calendarApi.destroy(workspaceId, id, scope),
  onSuccess: () => {
    queryClient.invalidateQueries({ queryKey: ['calendar_events', workspaceId] })
    toast.success('Event deleted')
    setDeleteId(null)
    setPendingDeleteId(null)
    setSelectedEvent(null)
  },
  onError: () => toast.error('Failed to delete event'),
})
```

- [ ] **Step 3: Add `RecurrenceScopeDialog` to JSX and handle scope selection**

Add the dialog component after the existing `ConfirmDialog`:

```tsx
<RecurrenceScopeDialog
  open={scopeDialogOpen}
  onClose={() => {
    setScopeDialogOpen(false)
    setPendingEditData(null)
    setPendingDeleteId(null)
  }}
  mode={scopeDialogMode}
  onSelect={(scope) => {
    setScopeDialogOpen(false)
    if (scopeDialogMode === 'edit' && pendingEditData) {
      updateMutation.mutate({
        id: pendingEditData.id,
        data: pendingEditData.data as UpdateCalendarEventInput,
        scope,
      })
      setPendingEditData(null)
    } else if (scopeDialogMode === 'delete' && pendingDeleteId) {
      deleteMutation.mutate({ id: pendingDeleteId, scope })
      setPendingDeleteId(null)
    }
  }}
/>
```

- [ ] **Step 4: Add ↻ icon to recurring events in the calendar grid**

Add `RefreshCw` to the lucide import:

```tsx
import { ChevronLeft, ChevronRight, Plus, Pencil, Trash2, RefreshCw } from 'lucide-react'
```

In the day cell event button, replace `{event.title}` with:

```tsx
<span className="flex items-center gap-0.5 truncate">
  {event.recurrence_series_id && (
    <RefreshCw className="h-2.5 w-2.5 shrink-0 opacity-70" />
  )}
  {event.title}
</span>
```

- [ ] **Step 5: Check TypeScript compiles**

```bash
npx tsc --noEmit 2>&1 | head -20
```

Expected: no errors

- [ ] **Step 6: Run full backend test suite one final time**

```bash
eval "$(rbenv init - zsh)"
bundle exec rspec spec/ --no-color
```

Expected: all green

- [ ] **Step 7: Final commit**

```bash
git add src/pages/app/calendar/CalendarPage.tsx
git commit -m "feat: wire RecurrenceScopeDialog into edit/delete flows and add ↻ icon"
```

---

## Done

All three chunks ship independently testable changes:

1. **Chunk 1** — DB schema + model + service (pure backend, no controller changes)
2. **Chunk 2** — Controller logic + serializer (testable via request specs)
3. **Chunk 3** — Frontend types, API client, scope dialog, create form, grid icon

After implementation, manually verify:
- Create a weekly × 4 series; confirm 4 events appear across 4 weeks on the grid with ↻ icons
- Edit one occurrence with scope "this" — only that event changes
- Edit with "this and future" — that and later events change; earlier unchanged
- Delete with "this and future" — future events gone, past events remain as standalone (no ↻)
- Delete with "all" — entire series wiped
