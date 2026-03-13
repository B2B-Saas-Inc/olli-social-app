# Recurring Calendar Events — Design Spec

**Date:** 2026-03-13
**Status:** Approved

---

## Overview

Add recurring event support to the content calendar. Users can create events that repeat on a schedule (daily, weekly, monthly, every N units), with a choice of end condition (after N occurrences or by a specific date). Edit and delete operations on recurring events prompt the user to choose a scope: just this occurrence, this and all future, or all occurrences.

---

## Data Model

### New table: `recurrence_series`

| Column | Type | Constraints | Notes |
|---|---|---|---|
| `id` | uuid | PK | pgcrypto |
| `workspace_id` | uuid | FK, not null | for scoping |
| `frequency` | string | not null | `daily`, `weekly`, `monthly` |
| `interval` | integer | not null, default 1 | "every N units" |
| `end_type` | string | not null | `after_occurrences` or `by_date` |
| `occurrences` | integer | nullable | used when `end_type = after_occurrences` |
| `ends_on` | date | nullable | used when `end_type = by_date` |
| `created_at` | datetime | not null | |
| `updated_at` | datetime | not null | |

Indexes: `workspace_id`.

### `calendar_events` additions

| Column | Type | Constraints | Notes |
|---|---|---|---|
| `recurrence_series_id` | uuid | nullable FK → `recurrence_series.id` | null for non-recurring events |
| `occurrence_index` | integer | nullable | 0-based position in series |

Index: `recurrence_series_id`.

**Cap:** Series generation is hard-capped at 365 occurrences regardless of end condition.

---

## Backend

### `RecurrenceSeries` model

- `belongs_to :workspace`
- `has_many :calendar_events`
- Validates `frequency` inclusion in `%w[daily weekly monthly]`
- Validates `end_type` inclusion in `%w[after_occurrences by_date]`
- Validates `interval` numericality, greater than 0
- Validates `occurrences` presence when `end_type = after_occurrences`
- Validates `ends_on` presence when `end_type = by_date`

### `RecurrenceExpansionService`

Single responsibility: given a `scheduled_for` datetime and a `RecurrenceSeries`, return an array of occurrence datetimes.

```
RecurrenceExpansionService.new(series, scheduled_for).call
# => [DateTime, DateTime, ...]
```

Logic:
- Start from `scheduled_for`
- Advance by `interval` units of `frequency` per step
- Stop when: occurrence count reaches series `occurrences`, or date exceeds series `ends_on`, or 365 occurrences generated (hard cap)

### `CalendarEventsController` changes

**Create (`POST /workspaces/:workspace_id/calendar_events`)**

If `recurrence` params are present:
1. Create `RecurrenceSeries` with the rule
2. Call `RecurrenceExpansionService` to get all datetimes
3. Bulk-insert one `CalendarEvent` per datetime, each with the same base attributes, `recurrence_series_id`, and `occurrence_index`
4. Return the first event (index 0) as the response

If no `recurrence` params: existing behavior unchanged.

**Update (`PATCH /workspaces/:workspace_id/calendar_events/:id`)**

If the event has a `recurrence_series_id`, `recurrence_scope` param is required. Behavior:

| `recurrence_scope` | Events updated |
|---|---|
| `this` | Only the targeted event row |
| `this_and_future` | All events in the series where `occurrence_index >= current` |
| `all` | All events in the series |

For `this_and_future` and `all`, only mutable fields are mass-updated: `title`, `content`, `platform`, `assigned_to_id`, `status`. `scheduled_for` is NOT bulk-updated (each occurrence has its own datetime).

Non-series events ignore `recurrence_scope`.

**Delete (`DELETE /workspaces/:workspace_id/calendar_events/:id`)**

Same `recurrence_scope` logic as update. Additionally:
- `this_and_future` where `occurrence_index = 0`: destroys the series record (and all events cascade)
- `all`: destroys the series record (cascade handles events)
- `this`: destroys only the single row; series record and siblings untouched

**Strong params additions:**

```ruby
params.require(:calendar_event).permit(
  :title, :content, :platform, :scheduled_for,
  :campaign_id, :assigned_to_id, :status, :recurrence_scope,
  recurrence: [:frequency, :interval, :end_type, :occurrences, :ends_on]
)
```

### `CalendarEventSerializer`

Add attributes: `recurrence_series_id`, `occurrence_index`.

---

## Frontend

### Types (`src/types/api.ts`)

```typescript
interface RecurrenceRule {
  frequency: 'daily' | 'weekly' | 'monthly'
  interval: number
  end_type: 'after_occurrences' | 'by_date'
  occurrences?: number
  ends_on?: string // ISO date
}

// CalendarEvent gains:
recurrence_series_id: string | null
occurrence_index: number | null

// CreateCalendarEventInput gains:
recurrence?: RecurrenceRule

// UpdateCalendarEventInput gains:
recurrence_scope?: 'this' | 'this_and_future' | 'all'
```

### Create dialog (`CalendarPage.tsx`)

Add a "Repeat" toggle below the date/time field. When enabled, reveal:

1. **Frequency** — Select: Daily / Weekly / Monthly
2. **Interval** — Number input: "Every [N] [days/weeks/months]"
3. **Ends** — Radio group:
   - "After N occurrences" → number input
   - "By date" → date picker

Recurrence fields are included in the create mutation payload under `recurrence` key when the toggle is on.

### Scope prompt dialog

A reusable `RecurrenceScopeDialog` component. Shown as an interstitial when:
- User submits an edit on an event where `recurrence_series_id` is set
- User confirms a delete on an event where `recurrence_series_id` is set

Options:
- "Just this event"
- "This and all future events"
- "All events in the series"

On selection, the original operation proceeds with `recurrence_scope` included in the payload.

### Calendar grid

Recurring events (where `recurrence_series_id` is non-null) display a small repeat icon (↻) after the title in the day cell, visually distinguishing them from one-off events.

---

## Constraints & Edge Cases

- **Cap:** 365 occurrences max. Backend enforces; frontend should display a warning if a user's inputs would exceed this.
- **`scheduled_for` on bulk updates:** Never bulk-overwritten. Each occurrence retains its own datetime.
- **`this_and_future` split:** Does not create a new series record — it simply operates on the subset of rows by index.
- **Non-recurring events:** All new `recurrence_scope` logic is gated on `recurrence_series_id.present?`. Zero behavior change for plain events.
- **Cascade deletes:** `recurrence_series` `has_many :calendar_events, dependent: :destroy` handles cleanup when the series is destroyed.
