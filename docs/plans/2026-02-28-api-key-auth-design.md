# API Key Authentication — Design

**Date:** 2026-02-28
**Status:** Approved

## Overview

Allow users to generate personal API keys in their profile settings. Keys authenticate as the owning user (user-level scope), are long-lived until manually revoked, and are accepted via either `Authorization: Bearer olli_sk_...` or `X-API-Key: olli_sk_...` headers.

## Data Model

**`ApiKey` model** (`app/models/api_key.rb`)

| Column | Type | Notes |
|---|---|---|
| `id` | uuid (PK) | pgcrypto |
| `user_id` | uuid FK | Owner |
| `name` | string | User-supplied label (e.g. "CI Pipeline") |
| `token_prefix` | string | First 8 chars of raw token (plain, for fast lookup) |
| `token_digest` | string | bcrypt hash of full raw token |
| `last_used_at` | datetime | Updated on each authenticated request |
| `created_at` | datetime | |

- Raw token format: `olli_sk_<32 random hex bytes>`
- Token shown to user **once** on creation; only digest stored thereafter
- Limit: 10 keys per user

## Backend — Auth Flow

Override `ApplicationController#authenticate_user!`:

1. Check `Authorization` header for prefix `olli_sk_` (not a JWT)
2. Check `X-API-Key` header as fallback
3. If API key found:
   a. Extract `token_prefix` (first 8 chars)
   b. Find `ApiKey` records for that prefix (narrow candidates)
   c. Verify full token against `token_digest` with bcrypt
   d. Set `current_user = api_key.user`
   e. Update `last_used_at` (fire-and-forget, no blocking)
4. If no API key: fall through to devise-jwt strategy
5. If key found but invalid: return 401

## API Endpoints

Routes nested under `/api/v1/profile`:

| Method | Path | Action |
|---|---|---|
| GET | `/api/v1/profile/api_keys` | List keys (name, prefix, last_used_at — no secrets) |
| POST | `/api/v1/profile/api_keys` | Create key; returns raw token once |
| DELETE | `/api/v1/profile/api_keys/:id` | Revoke/delete key |

## Frontend — ProfileTab

New "API Keys" card added in `src/pages/app/settings/ProfileTab.tsx`:

- Table showing existing keys: name, prefix (`olli_sk_xxxxxxxx...`), created date, last used
- "Generate New Key" button → dialog with name input → on submit shows raw token + copy button + "This token won't be shown again" warning
- Each row has a "Revoke" button with confirmation

## Files to Create/Modify

### Backend
- `db/migrate/<timestamp>_create_api_keys.rb` — new migration
- `app/models/api_key.rb` — new model
- `app/controllers/api/v1/api_keys_controller.rb` — new controller
- `app/serializers/api_key_serializer.rb` — new serializer
- `app/controllers/application_controller.rb` — override `authenticate_user!`
- `config/routes.rb` — add api_keys routes under profile

### Frontend
- `src/api/apiKeys.ts` — new API client
- `src/pages/app/settings/ProfileTab.tsx` — add API Keys card
