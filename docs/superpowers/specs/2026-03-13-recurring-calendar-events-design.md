# Recurring Calendar Events — Design Spec

**Date:** 2026-03-13
**Status:** Approved

---

## Overview

Add recurring event support to the content calendar. Users can create events that repeat on a schedule (daily, weekly, monthly, every N units), with a choice of end condition (after N occurrences or by a specific date). Edit and delete operations on recurring events prompt the user to choose a scope: just this occurrence, this and all future, or all occurrences.

---

## Data Model

### New table: `recurrence_series`

| Column | Type | Constraints |
|---|---|---|
| `id` | uuid | PK (pgcrypto) |
| `workspace_id` | uuid | FK, not null |
| `frequency` | string | not null: `daily`, `weekly`, `monthly` |
| `interval` | integer | not null, default 1 |
| `end_type` | string | not null: `after_occurrences` or `by_date` |
| `occurrences` | integer | nullable |
| `ends_on` | date | nullable |
| `created_at` | datetime | not null |
| `updated_at` | datetime | not null |

Migration: use `t.references :workspace, null: false, foreign_key: true, type: :uuid` for the workspace FK. Use `t.timestamps`.

No DB check constraint on `occurrences`/`ends_on` mutual exclusivity — application-only validation intentional. Direct DB inserts bypassing the model are not a supported path.

### `calendar_events` additions

| Column | Type | Constraints |
|---|---|---|
| `recurrence_series_id` | uuid | nullable FK → `recurrence_series.id` |
| `occurrence_index` | integer | nullable, 0-based position in series |

Indexes: `recurrence_series_id`; unique partial index on `[recurrence_series_id, occurrence_index]` WHERE `recurrence_series_id IS NOT NULL`.

Re-insertion at a previously deleted `occurrence_index` is not a supported operation. Gaps from `this` deletes are permanent.

**Cap:** Series generation is hard-capped at 365 occurrences.

---

## Backend

### `RecurrenceSeries` model

```ruby
include WorkspaceScoped  # adds belongs_to :workspace, validates workspace_id presence
include Auditable        # adds scopes only — no callbacks

has_many :calendar_events, dependent: :delete_all  # Auditable is scopes-only; no callbacks fire on deletion; delete_all is correct and consistent with bulk-delete usage throughout this spec
```

Validations:
- `frequency` inclusion in `%w[daily weekly monthly]`
- `end_type` inclusion in `%w[after_occurrences by_date]`
- `interval` numericality: integer only, > 0
- When `end_type = after_occurrences`: `occurrences` presence and numericality (>= 1, <= 365); `ends_on` must be null
- When `end_type = by_date`: `ends_on` presence; `occurrences` must be null

**Pundit policy:** `RecurrenceSeries` does not require its own Pundit policy. It is created as part of the calendar event creation flow, authorized implicitly through `CalendarEventPolicy#create?`. The series is an internal resource with no direct API endpoint; it is never authorized as a standalone record.

### `RecurrenceExpansionService`

Single responsibility: given a `scheduled_for` datetime and a `RecurrenceSeries`, return an array of occurrence datetimes.

```ruby
RecurrenceExpansionService.new(series, scheduled_for).call
# => [DateTime, ...]  # always >= 1 element
```

**Expansion logic:**
- All datetimes in UTC. Timezone support is out of scope.
- Start from `scheduled_for` (index 0). Advance by `interval` units per step: `interval.days`, `interval.weeks`, `interval.months`.
- `monthly` uses `n.months.since(base)` — clamps to last day of month (e.g., Jan 31 + 1 month = Feb 28). Day-of-week monthly recurrence is out of scope.
- Stop at first condition met:
  - `after_occurrences`: count reaches `series.occurrences`
  - `by_date`: `next_occurrence.to_date > series.ends_on` — exclusive; an occurrence whose `.to_date == ends_on` IS included (last day is in range)
  - Hard cap: 365 occurrences generated
- **Minimum-occurrence guarantee:** Returns `[scheduled_for]` if expansion produces zero results (safety net; controller rejects the pathological case first).

**`ends_on` boundary worked example:** `scheduled_for = 2026-04-01 09:00 UTC`, `ends_on = 2026-04-01`, daily × 1. Guard: `2026-04-01 < 2026-04-01` → false, passes. Expansion: first = `2026-04-01 09:00` included; next = `2026-04-02`, `.to_date > 2026-04-01` → stop. Result: 1 occurrence. Correct and intended.

### `CalendarEventsController` changes

#### Create (`POST /workspaces/:workspace_id/calendar_events`)

If `recurrence` params are present:

1. Build + validate `RecurrenceSeries` scoped to `current_workspace`. Return 422 `code: "invalid_recurrence"`, `details: series.errors.full_messages` if invalid.
2. **Controller date guard:** if `end_type = by_date` and `ends_on < scheduled_for.to_date` → return 422 `code: "invalid_recurrence"`, message: "`ends_on` must be on or after the first event date." Same-day `ends_on` is allowed.
3. Call `RecurrenceExpansionService` to get all datetimes.
4. **Transaction:** save series, then for each datetime, build a `CalendarEvent` with shared base attributes (`title`, `content`, `platform`, `campaign_id`, `assigned_to_id`, `user_id: current_user.id`) plus `recurrence_series_id` and `occurrence_index`, then `save!`. Use individual `save!` calls (not `insert_all`) so model validations fire. Any failure raises and rolls back the entire transaction. Note: `Auditable` adds only scopes — no callbacks fire on save. Individual saves are used for validation correctness, not callbacks.
5. Return event at index 0 as the response.
6. **PostHog:** fire one `content_scheduled` event with `is_recurring: true` and `occurrence_count: N` where N = actual number of events saved (after 365 cap / `by_date` cutoff — not the requested `occurrences` value).

If no `recurrence` params: existing behavior unchanged.

#### Update (`PATCH /workspaces/:workspace_id/calendar_events/:id`)

1. Authorize via Pundit on the targeted event.
2. Read `recurrence_scope` from top-level `params[:recurrence_scope]` — intentionally not nested under `calendar_event`.
3. If `recurrence_series_id` is present and `recurrence_scope` is absent: return 422 `{ error: { code: "missing_recurrence_scope", message: "recurrence_scope is required for recurring events" } }`.

**Recurrence parameters are immutable after creation.** `recurrence` sub-hash not permitted in update params.

| `recurrence_scope` | Events updated |
|---|---|
| `this` | Targeted row only |
| `this_and_future` | All events where `occurrence_index >= current_event.occurrence_index` |
| `all` | All events in the series |

`this_and_future` from `occurrence_index = 0` is treated identically to `all`.

**`occurrence_index` is the authoritative ordering** — not `scheduled_for`. Rationale: `scheduled_for` can be individually edited via `this` updates, causing time order to diverge from index order. All `>= current_index` scoping uses the index.

**Bulk-updated fields for `this_and_future` and `all`:** `title`, `content`, `platform`, `assigned_to_id`, `status`. Implemented via `update_all` on the scoped relation — this is a direct SQL update that bypasses validations and callbacks. This is acceptable: data originates from the controller's strong params (already validated) and `Auditable` adds only scopes (no callbacks). Note this explicitly so future engineers understand the trade-off.

**`scheduled_for` and non-whitelisted fields (e.g., `campaign_id`):** Applied only to the targeted event row regardless of scope. Not propagated to siblings. No 422.

**Display ordering:** Index action continues to order by `scheduled_for: :asc` for display. `occurrence_index` used only for scoping operations.

**Series record:** Never modified on update. Display metadata only.

**`notify_assignee` on bulk assignment change:** Before calling `update_all`, capture `original_assigned_to_id = @calendar_event.assigned_to_id` and `new_assigned_to_id = calendar_event_params[:assigned_to_id]`. If they differ and `new_assigned_to_id` is present and is not `current_user.id`, call `@calendar_event.reload` then `notify_assignee(@calendar_event)` once. The reload ensures `@calendar_event` reflects the updated `assigned_to_id` (since `update_all` bypasses the in-memory object). This sends one notification to the new assignee using the existing `NotificationService` with type `content_published`. Note: `content_published` is semantically incorrect for assignment notifications — this is a pre-existing issue in the non-recurring path being carried forward intentionally for parity.

**Authorization:** Bulk operations authorized by Pundit policy check on targeted event only. Intentional.

Non-series events: `recurrence_scope` ignored.

#### Delete (`DELETE /workspaces/:workspace_id/calendar_events/:id`)

1. Authorize via Pundit on targeted event.
2. Same top-level `recurrence_scope` and missing-param 422 as update.

| `recurrence_scope` | Behavior |
|---|---|
| `this` | Destroy targeted row only. Series and siblings untouched. |
| `this_and_future` | See destruction sequence below. |
| `all` | `series.destroy` — cascade via `dependent: :delete_all` deletes all events in one SQL statement. |

**`this_and_future` destruction sequence:**

Check for past events: `series.calendar_events.where("occurrence_index < ?", current_event.occurrence_index).exists?` — index-based, not time-based (rationale: `scheduled_for` can diverge from index order via individual `this` edits).

Wrap the entire sequence in a transaction:

- **Branch A — past events exist:**
  1. `series.calendar_events.where("occurrence_index >= ?", current_event.occurrence_index).delete_all` — SQL delete; no callbacks. `Auditable` adds only scopes so no callbacks are lost.
  2. `series.calendar_events.where("occurrence_index < ?", current_event.occurrence_index).update_all(recurrence_series_id: nil, occurrence_index: nil)` — must complete before step 3 so `dependent: :delete_all` finds no records
  3. `series.destroy` — `dependent: :delete_all` re-queries `series.calendar_events` and finds zero records (all deleted in step 1 or detached in step 2). Cascade is a no-op. Series record is destroyed cleanly.

- **Branch B — no past events (includes `occurrence_index = 0`, or all prior events gap-deleted):**
  1. `series.destroy` — `dependent: :delete_all` deletes all remaining events in one SQL statement.

Consistency note: both `update_all` (step A2) and `delete_all` (step A1) are SQL-only operations; `Auditable` has no callbacks so nothing is bypassed. The transaction ensures atomicity — if `series.destroy` fails after `delete_all` and `update_all` have run, all three operations roll back.

After Branch A: past events have `recurrence_series_id = nil` and `occurrence_index = nil`. They become standalone events. The `↻` icon checks `recurrence_series_id`, so it correctly disappears. This is the intended behavior.

#### Strong params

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

`recurrence` sub-hash used on create only.

### `CalendarEventSerializer`

Add flat attributes: `recurrence_series_id`, `occurrence_index`.

Add nested `recurrence` object (nil when no series):

```ruby
attribute :recurrence do |event|
  next nil unless event.recurrence_series
  {
    frequency:   event.recurrence_series.frequency,
    interval:    event.recurrence_series.interval,
    end_type:    event.recurrence_series.end_type,
    occurrences: event.recurrence_series.occurrences,
    ends_on:     event.recurrence_series.ends_on&.iso8601,
  }
end
```

**N+1 prevention:** Index action must eager-load: `includes(:user, :assigned_to, :campaign, :recurrence_series)`.

---

## Frontend

### Types (`src/types/api.ts`)

```typescript
interface RecurrenceRule {
  frequency: 'daily' | 'weekly' | 'monthly'
  interval: number
  end_type: 'after_occurrences' | 'by_date'
  occurrences?: number  // present when end_type = 'after_occurrences'
  ends_on?: string      // ISO date, present when end_type = 'by_date'
}

// CalendarEvent gains:
recurrence_series_id: string | null
occurrence_index: number | null
recurrence: RecurrenceRule | null

// CreateCalendarEventInput gains:
recurrence?: RecurrenceRule

// recurrence_scope sent as root key alongside calendar_event:
// { calendar_event: { title: '...' }, recurrence_scope: 'this_and_future' }
// Delete: { data: { recurrence_scope: 'all' } }
```

### Create dialog

Add a "Repeat" toggle below the date/time field. When enabled, reveal:

1. **Frequency** — Select: Daily / Weekly / Monthly
2. **Interval** — Number input: "Every [N] [days/weeks/months]" (min 1, integer)
3. **Ends** — Radio group:
   - "After N occurrences" → number input (min 1, max 365)
   - "By date" → date picker; frontend validates date is on or after `scheduled_for`

**365-cap warning:** Show inline warning when estimated count > 365:
- `after_occurrences`: compare directly to 365
- `by_date`: estimate as `Math.ceil(daysBetween / interval)` using 1/7/30 days per frequency (approximation; backend enforces actual cap)

Edit form does **not** show recurrence fields. Rules are immutable after creation.

### `RecurrenceScopeDialog` component

Shown as interstitial before:
- Edit save when `event.recurrence_series_id` is non-null
- Delete confirm when `event.recurrence_series_id` is non-null

**Props:** `open`, `onClose`, `onSelect(scope: 'this' | 'this_and_future' | 'all')`, `mode: 'edit' | 'delete'`

**Options:** "Just this event" / "This and all future events" / "All events in the series"

On selection, dialog closes and the operation proceeds with `recurrence_scope` at root of request body. If API returns 422 `missing_recurrence_scope`: generic toast "Something went wrong. Please try again."

### Calendar grid

Recurring events (where `recurrence_series_id` is non-null) display a ↻ icon in the day cell chip. After `this_and_future` delete, detached past events correctly lose the icon.

---

## Constraints & Edge Cases

| Constraint | Behavior |
|---|---|
| 365 cap | Backend enforces; frontend warns locally |
| `occurrences` max | 365 validated on model |
| `ends_on` boundary | Exclusive (`> ends_on`); last day IS included |
| Same-day `ends_on` | Allowed; produces 1 occurrence |
| `ends_on < scheduled_for.to_date` | 422 `invalid_recurrence` at controller |
| `scheduled_for` on bulk update | Targeted row only; future datetimes unchanged |
| Non-whitelisted fields on bulk | Targeted row only; no 422 |
| `this_and_future` from index 0 | = `all` (update and delete) |
| `occurrence_index` authority | Authoritative for scoping; `scheduled_for` can diverge via `this` edits |
| Display ordering | `scheduled_for: :asc` unchanged; `occurrence_index` used for scoping only |
| Index gaps | Acceptable; permanent |
| Timezone | UTC only; out of scope |
| Monthly edge | `n.months.since` — last-day clamp |
| Missing `recurrence_scope` | 422 `missing_recurrence_scope` |
| Non-recurring events | Zero behavior change |
| Recurrence rules | Immutable after creation |
| Bulk insert approach | Individual `save!` in transaction; validates model; `Auditable` is scopes-only |
| `user_id` in bulk insert | `current_user.id` included in shared attributes |
| `WorkspaceScoped` on RecurrenceSeries | Included |
| Pundit for RecurrenceSeries | No separate policy; authorized through `CalendarEventPolicy#create?` |
| Bulk update approach | `update_all` — SQL only, bypasses validations; acceptable (data from strong params) |
| `this_and_future` delete: steps A1-A3 | Wrapped in transaction; `delete_all` → `update_all` detach → `series.destroy` |
| `Auditable` callbacks | None — `Auditable` is scopes only; `delete_all` is correct throughout |
| `dependent: :delete_all` | Used on `has_many :calendar_events`; consistent with SQL-only bulk deletes in controller |
| Detached past events | Standalone; `↻` disappears (correct) |
| Series record on update | Not modified |
| `end_type` mutual exclusivity | App-only validation; no DB check constraint |
| N+1 | `includes(:recurrence_series)` on index |
| Uniqueness | Partial unique index on `[recurrence_series_id, occurrence_index]` |
| `recurrence_scope` placement | Root key; intentional |
| Bulk auth | Targeted event Pundit check only; intentional |
| PostHog `occurrence_count` | Actual events saved; not requested value |
| `notify_assignee` on bulk | Capture original + new `assigned_to_id` before `update_all`; call `@calendar_event.reload` after; one notification to new assignee |
| `content_published` type misuse | Pre-existing semantic mismatch; carried forward intentionally for parity |
| Migration FK syntax | `t.references :workspace, null: false, foreign_key: true, type: :uuid` |
