# LinkedIn Publish Now & Scheduled Posting — Design

**Date:** 2026-02-28
**Status:** Approved

## Overview

Add "Post Now" and "Schedule" publishing flows to the Compose page, sending content directly to a connected LinkedIn account (personal profile or organization page) either immediately or at a scheduled time.

## Approach

Use `CalendarEvent` as the canonical publish record. Drafts remain work-in-progress; publishing creates a `CalendarEvent` from the draft content. Solid Queue's `set(wait_until:)` handles scheduled dispatch with no polling.

## Data Model

**Migration:** `add_publishing_fields_to_calendar_events`

| Column | Type | Notes |
|---|---|---|
| `integration_id` | `uuid, FK → integrations, null: true` | LinkedIn integration used to publish |
| `author_type` | `string, null: true` | `"personal"` or `"organization"` |
| `linkedin_post_id` | `string, null: true` | LinkedIn URN returned after successful publish |

No changes to `drafts` table. `CalendarEvent` already has `status` (scheduled/published/failed), `scheduled_for`, `platform`, and `content`.

## Backend

### Routes

Added as member routes on drafts (inside workspace scope):

```ruby
resources :drafts do
  member do
    post :publish_now
    post :schedule
  end
end
```

### New Controller: `Api::V1::DraftPublishingController`

**`POST /api/v1/workspaces/:workspace_id/drafts/:draft_id/publish_now`**

Params: `integration_id`, `author_type` (`"personal"` | `"organization"`)

1. Load draft (scoped to workspace)
2. Load integration (scoped to workspace, must be active LinkedIn)
3. Create `CalendarEvent` with `status: :published`, `scheduled_for: Time.current`, `integration_id`, `author_type`, `platform: "linkedin"`, `content` from draft
4. Enqueue `PublishLinkedinPostJob.perform_later(calendar_event.id)`
5. Return the calendar event

**`POST /api/v1/workspaces/:workspace_id/drafts/:draft_id/schedule`**

Params: `integration_id`, `author_type`, `scheduled_for` (ISO8601)

1. Load draft and integration (same validations)
2. Create `CalendarEvent` with `status: :scheduled`
3. Enqueue `PublishLinkedinPostJob.set(wait_until: scheduled_for).perform_later(calendar_event.id)`
4. Return the calendar event

Both actions require workspace membership. Failures (missing integration, validation errors) return standard `render_error` responses.

### New Job: `PublishLinkedinPostJob`

Queue: `:integrations`

1. Load `CalendarEvent` with integration preloaded
2. Instantiate `Linkedin::PostService` with the integration
3. Call `create_user_post` or `create_organization_post` based on `author_type`
4. **On success:** update `status: :published`, save `linkedin_post_id` from response
5. **On failure:** update `status: :failed`, call `NotificationService.create` to send an in-app notification to `calendar_event.user` with message and link

## Frontend

### Compose Page Changes

Replace current inert Schedule button and add new Post Now button. Both share an account picker dialog pattern.

**Post Now dialog:**
- Dropdown of available LinkedIn accounts (personal profile + org page if configured)
- "Post Now" submit button
- On click: save draft → `POST /publish_now` with `integration_id` + `author_type`
- On success: toast "Posted to LinkedIn!" → navigate to `/calendar`
- No integration connected: show prompt linking to Settings → Integrations

**Schedule dialog (updated):**
- Same account picker dropdown
- `datetime-local` picker (min: 1 minute from now)
- "Schedule Post" submit button
- On click: save draft → `POST /schedule` with `integration_id` + `author_type` + `scheduled_for`
- On success: toast "Post scheduled!" → navigate to `/calendar`

**Account picker data source:**
`GET /api/v1/workspaces/:workspace_id/integrations` (existing endpoint). LinkedIn integration `platform_settings` contains `display_name`, `profile_picture_url` for personal, and `selected_organization_name`, `selected_organization_id` for org. Options are built from this at dialog open time.

**Two-step submit (transparent to user):**
1. `POST /drafts` → get draft ID
2. Immediately `POST /drafts/:id/publish_now` or `/schedule`

Both steps fire in sequence on a single button click. Loading state covers both.

## Error Handling

| Scenario | Behaviour |
|---|---|
| No LinkedIn integration connected | Dialog shows "Connect LinkedIn" prompt, submit disabled |
| LinkedIn token expired at publish time | Job catches error, marks event `failed`, sends notification |
| LinkedIn API error (rate limit, etc.) | Same — `failed` + notification |
| `scheduled_for` in the past | Controller validates and returns 422 |
| Draft has no content | Frontend disables Post Now / Schedule buttons |
