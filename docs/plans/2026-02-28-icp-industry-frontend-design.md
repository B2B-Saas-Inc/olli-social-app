# ICP & Industry Frontend Design

## Goal

Add a "Targeting" tab to the Settings page where workspace admins can manage Ideal Customer Profiles (ICPs) and Industries.

## Location

New tab in `src/pages/app/settings/SettingsPage.tsx` alongside Company, Team, Billing, Integrations.

## Components

### TargetingTab

Two Cards stacked vertically.

**Card 1: Industries**
- Table: Name | Created | Delete button
- "Add Industry" button → dialog with single name field
- Duplicate name shows API validation error

**Card 2: ICPs**
- Table: Name | Criteria count badge | Created | Edit + Delete buttons
- "Add ICP" / "Edit ICP" dialog:
  - Name field
  - Key-value pair editor: list of `[key input] [value input] [remove row]` rows
  - "Add criterion" button to append a new row

## Data Flow

- React Query (`useQuery` / `useMutation` / `useQueryClient`) — same pattern as TeamTab
- `queryKey: ['icps', workspaceId]` and `['industries', workspaceId]`
- Toasts on success/error via react-hot-toast
- ConfirmDialog for deletes

## New Files

- `src/api/targeting.ts` — `icpsApi` and `industriesApi` (list, create, update, destroy)
- `src/pages/app/settings/TargetingTab.tsx`

## Modified Files

- `src/pages/app/settings/SettingsPage.tsx` — add Targeting tab trigger + content
- `src/types/index.ts` — verify `CreateICPInput` / `CreateIndustryInput` types exist (they do)

## API Shape

```
GET    /workspaces/:id/icps         → { data: [...], meta: {...} }
POST   /workspaces/:id/icps         → { icp: { name, criteria: { key: value, ... } } }
PATCH  /workspaces/:id/icps/:id     → { icp: { name, criteria: { key: value, ... } } }
DELETE /workspaces/:id/icps/:id

GET    /workspaces/:id/industries   → { data: [...], meta: {...} }
POST   /workspaces/:id/industries   → { industry: { name } }
DELETE /workspaces/:id/industries/:id
```

## Criteria Key-Value Format

The `criteria` field is stored as JSONB. In the UI it is represented as an ordered list of `{ key: string, value: string }` pairs. On save, converted to `Record<string, string>`. On load, converted back to pair list with `Object.entries(criteria)`.
