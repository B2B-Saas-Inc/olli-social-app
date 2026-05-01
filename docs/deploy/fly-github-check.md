# Fly.io GitHub Check — known noise

## TL;DR

The check named **"Fly.io"** that appears red on every PR and main-branch commit is **noise from Fly's own GitHub App** and does **not** block anything. The actual deploy succeeds (look for the green **"Deploy to Fly.io / Deploy app"** check, which is our workflow).

## What's actually happening

Two independent things attempt to deploy on every push to `main`:

| Check | Source | Status |
|---|---|---|
| `Deploy to Fly.io / Deploy app` | `.github/workflows/deploy.yml` (this repo) | ✅ green — actual production deploy |
| `Fly.io` | `fly-io` GitHub App (installed by Fly when you connected the repo) | 🔴 red — see below |

The Fly GitHub App's auto-deploy runs `fly launch`-style logic that assumes a Postgres app named `<app>-db` (i.e. `olli-social-api-db`). Production Postgres is named `olli-social-db` instead, so the App tries to provision the missing one:

```
Creating postgres cluster in organization personal
Creating app...
Error: failed to run mutation($input: CreateAppInput!) ...:
  Not authorized to deploy this app.
unsuccessful command 'flyctl pg create --flex --org personal --name olli-social-api-db ...'
```

The `FLY_API_TOKEN` deploy token (correctly) lacks permission to create new apps, so the auto-provision fails. The actual machine deploy via our own workflow already succeeded by then, so production is unaffected.

## How to silence it

### Option A — recommended: uninstall the Fly GitHub App for this repo

1. Visit https://github.com/settings/installations (or your org's equivalent)
2. Find **"Fly.io"** in the installed apps list
3. Click **Configure**
4. Under **"Repository access"**, switch to **"Only select repositories"** and **remove** `olli-social-app`
5. Save

After this, only our `.github/workflows/deploy.yml` runs on push, and the noisy Fly.io check disappears entirely.

### Option B: keep the App, just disable per-app auto-deploy

If you want the Fly App available for other repos:

1. Go to https://fly.io/apps/olli-social-api/settings
2. Find the **GitHub Integration** section
3. Disable auto-deploy for this app

### Option C: do nothing

The check is informational — it does **not** appear in branch protection (verify via `gh api repos/ejwhite7/olli-social-app/branches/main/protection`). PRs can be merged regardless of its status. If the visual noise on the PR page is acceptable, no action is needed.

## Why we don't fix it from the repo side

The Fly GitHub App's deploy logic is opaque to us. We can't change the convention it uses to look up the Postgres app, and there's no `fly.toml` flag that disables the App's auto-deploy (only the dashboard or installation settings can do that).

## Verifying the situation

```bash
# Confirm two deploy checks per push:
gh api repos/ejwhite7/olli-social-app/commits/main/check-runs \
  --jq '.check_runs[] | select(.name | test("Deploy|Fly")) | "\(.conclusion)\t\(.name)\t\(.app.slug)"'

# Expected:
# success   Deploy app   github-actions
# failure   Fly.io       fly-io          ← the noisy one
```

```bash
# Confirm production is healthy regardless:
fly status --app olli-social-api
```
