# Targeting Redesign Design

## Goal

Add `description` and `criteria` (key-value pairs) to both ICPs and Industries, plus bulk CSV import with template download for each.

## Data Model

### Migrations
- `icps`: add `description text` (nullable)
- `industries`: add `description text` (nullable), `criteria jsonb default {}, not null`

### No schema changes to:
- ICP `criteria` (already jsonb)
- ICP/Industry `name` uniqueness constraints (unchanged)

## Backend

### Serializers
- `IcpSerializer`: add `description`
- `IndustrySerializer`: add `description`, `criteria`

### Controllers — strong params
- `IcpsController#icp_params`: add `description`
- `IndustriesController#industry_params`: add `description`, `criteria: {}`

### Import endpoints
Both controllers get a new `import` collection action:

```
POST /api/v1/workspaces/:workspace_id/icps/import
POST /api/v1/workspaces/:workspace_id/industries/import
```

- Accepts `multipart/form-data` with `file` param (CSV)
- Parses CSV, groups rows by `name`, builds `criteria` hash from `key`/`value` columns
- Creates records, skips on validation error (collecting error messages)
- Returns `{ imported: N, errors: [{ row: N, name: "...", message: "..." }] }`
- Authorized via `create?` policy (admin only)

### Routes
```ruby
resources :icps do
  collection { post :import }
end
resources :industries do
  collection { post :import }
end
```

## CSV Format

One row per criterion. Multiple rows with the same `name` are merged into one record.

```
name,description,key,value
Mid-Market VP,Decision makers at mid-sized companies,Job Title,VP of Marketing
Mid-Market VP,Decision makers at mid-sized companies,Company Size,50-200
Enterprise CTO,,Seniority,C-Level
SaaS Companies,,
```

- `description` taken from first row matching that `name`
- Rows with blank `key`/`value` create a record with no criteria
- Header row required

## Frontend

### Types (`src/types/index.ts`)
- `ICP`: add `description: string | null`
- `Industry`: add `description: string | null`, `criteria: Record<string, unknown>`
- `CreateICPInput`: add `description?: string`
- `CreateIndustryInput`: add `description?: string`, `criteria?: Record<string, unknown>`

### API client (`src/api/targeting.ts`)
- Both `icpsApi` and `industriesApi` get `import(workspaceId, file): Promise<{ imported: number, errors: ImportError[] }>`
- Sends `FormData` with `file` appended

### TargetingTab component
Both ICP and Industry dialogs updated:
- Add `description` textarea (optional)
- Industry dialog gets same key-value criteria editor as ICP

Both cards get two new buttons (top-right, next to "Add"):
- **Download Template** — generates CSV blob in browser and triggers download
- **Upload CSV** — file input (`.csv`) → calls import API → toast showing "X imported" or per-row errors

### Zod schemas
Both forms gain `description: z.string().max(500).optional()`
Industry form gains `criteria` array (same shape as ICP)
