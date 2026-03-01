# Snippet Variables Design

**Date:** 2026-03-01
**Status:** Approved

## Problem

Campaign messaging snippets support `{{ variableName }}` syntax as placeholders. When a user composes a post from a snippet, they should be prompted to fill in each variable before the content is finalized. The backend needs to surface which variables are present in each snippet so the frontend can drive that flow.

## Decision

Substitution happens on the **frontend only**. The API returns snippets with their variable names pre-extracted; the client prompts the user, substitutes values, and posts the final resolved content when creating a draft. No backend substitution, no new endpoints, no schema changes.

Variables are **free-form** — any `{{ word }}` the campaign author writes is valid.

## Design

### Variable Extraction

`Campaign` gains a class-level helper using a simple regex:

```ruby
SNIPPET_VAR_REGEX = /\{\{\s*(\w+)\s*\}\}/

def self.extract_variables(text)
  text.to_s.scan(SNIPPET_VAR_REGEX).flatten.uniq
end
```

This matches `{{firstName}}`, `{{ firstName }}`, etc. and returns deduplicated names.

### Serializer

`CampaignSerializer` overrides the `messaging_snippets` attribute to enrich each snippet:

```ruby
attribute :messaging_snippets do |campaign|
  Array(campaign.messaging_snippets).map do |snippet|
    text = snippet["text"].to_s
    { "text" => text, "variables" => Campaign.extract_variables(text) }
  end
end
```

### API Response Shape

Before:
```json
{ "messaging_snippets": [{ "text": "Hey {{firstName}}, I saw you at {{company}}" }] }
```

After:
```json
{ "messaging_snippets": [{ "text": "Hey {{firstName}}, I saw you at {{company}}", "variables": ["firstName", "company"] }] }
```

### Frontend Flow (not implemented here)

1. User selects a snippet — client reads `variables` array
2. If non-empty, client prompts user to fill each variable
3. Client substitutes `{{ name }}` → value in the text
4. Resolved content is POSTed to `POST /drafts` as `content`

### AI Generation Flow

Same: user fills in variables before hitting Generate. The AI receives fully resolved snippet text via `snippet_body`.

## Scope

- **In scope:** `Campaign.extract_variables`, `CampaignSerializer` attribute override, model spec, serializer spec
- **Out of scope:** Frontend implementation, validation that all variables are filled, predefined variable sets
