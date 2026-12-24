# AI tool parity: recent features × plan gates

What the in-app Olli avatar and the Olli MCP server (`olli-social-mcp`) can do with the features shipped on 2026-12-08, and which plan gate applies. Written 2026-12-08 against `origin/main` `df3a4bc`, then rebased onto `e2d083b` after PRs 255 and 257 merged.

## How the gates work

- **Plan gates** come from `PlanFeatureService::PLAN_FEATURES`, keyed by plan slug. The stored plan's feature list is not read for gates.
- **Module flags** come from `FeatureFlagService` (PostHog). `require_module` answers 404 `module_disabled` when one is off.
- **Who reaches the AI at all:**
  - The avatar needs `avatar_chat`, which is Team and Custom only (`AvatarController`, `VoiceController`).
  - The MCP signs in with a workspace API key. `BaseController#enforce_api_key_plan!` refuses every workspace-scoped API-key request without `api_access`, which is also Team and Custom only.
  - So today a Free workspace reaches neither surface. The per-feature checks below still run on every call. They protect against a plan table change (for example opening the avatar to Free), and against Team plans whose features differ.
- **Rule:** enforcement stays in the app. Avatar tools call the same services, policies and plan checks as the REST endpoints (`Ai::FeatureGate` builds the refusals). MCP tools call the REST endpoints and pass their error message through unchanged.
- **MCP errors:** `OlliClient` used to read only `error.message`, so a plan refusal (`{ error: "...", code: "feature_not_available", upgrade_url }`) reached the assistant as a bare `HTTP 403`. It now passes on all three shapes the API uses, adds field details, and says where to upgrade.

| Gate | Free | Team | Custom | Refusal text |
|---|---|---|---|---|
| `x_publishing` | no | yes | yes | `Social::XAccess::MESSAGE` |
| `branded_short_links` | no | yes | yes | `ShortLinks::DomainAccess::MESSAGE` |
| `studio` (plan) + `studio` (module flag) | no | yes | yes | "Studio is not available on your free plan…" / `module_disabled` |
| `analytics` (module flag, post metrics and X sync) | flag | flag | flag | `module_disabled` |
| `prospecting` (module) + `pixel_tracking` (plan) | no | yes | yes | "Pixel tracking requires a Team or Custom plan." |
| `remove_olli_signoff` (PR 255) | no | yes | yes | Free posts end with `Social::Signoff::TEXT` |

Legend for the matrix: **had** = existed before this branch; **added** = added on this branch; **follow-up** = left out, see the end.

## 1. Posting to X (PR 248), plan `x_publishing`

| Capability | API gate | Avatar | MCP |
|---|---|---|---|
| Connect X | `TwitterController` (`XAccess.check!`) | n/a (OAuth in the browser) | n/a |
| Publish or schedule to X | `CalendarEvent#x_is_in_plan`, run by `Social::Composer#check` and `#call` | **added:** `linkedin_direct_post` and `publish_draft` refuse with the upgrade message before preparing, and leave X accounts out of the choices on Free. Previously the refusal came only from the composer, prefixed with the account name. | **added:** `publish_draft` and `schedule_draft` take `social_account_id` (they were LinkedIn-only). `create_social_post` and `list_social_accounts` are new. The API's upgrade message is passed through. |
| Read X numbers | `ManualXSync` (`not_on_plan`) | **added:** `sync_x_post_metrics` | **added:** `sync_x_post_metrics` |
| Calendar notes with platform "twitter" (no account) | not a post: nothing is sent | had (`create_calendar_event`) | had |

## 2. Cross-network post metrics (PR 249), module `analytics`

| Capability | API gate | Avatar | MCP |
|---|---|---|---|
| Read per-post numbers on any network | `analytics` module on `GET analytics/posts` | **added:** `get_post_metrics` (network totals, coverage notes, per-post numbers, optional `platform`), behind the same module flag. **Fixed:** `get_analytics` summed LinkedIn numbers only; it now sums every network through `CalendarEvent::METRICS_SQL`. | **added:** `list_post_metrics`. `get_analytics` had. |
| Sync X now | `analytics` module + `x_publishing` | **added:** `sync_x_post_metrics` | **added:** `sync_x_post_metrics` |

## 3. @mention tags (PRs 250, 251), no plan gate (members and above)

| Capability | API gate | Avatar | MCP |
|---|---|---|---|
| Find people and companies to tag | `MentionProfilePolicy#index?` | **added:** `search_mentions` (workspace directory; `include_bluesky` adds Bluesky's public typeahead) | **added:** `search_mentions`, `search_bluesky_mentions` |
| Save a tag (suggestion key, or LinkedIn URL/URN) | `MentionProfilePolicy#create?` | **added:** `create_mention` returns the `@[Name](mention:<id>)` token to put in the post | **added:** `create_mention`, `get_mentions` |
| Tag in a post | `Mentions::Renderer` at publish; `PostRules` counts the rendered text | **added:** the post-writing tool descriptions explain the token. Tokens pass through drafts and posts unchanged. | Same, in `create_draft`, `create_social_post` and the publish tools. |

## 4. Short links, UTM, branded domains, clicks (PR 252), plan `branded_short_links` for own domains

| Capability | API gate | Avatar | MCP |
|---|---|---|---|
| Read link and UTM settings | member | **added:** `get_link_settings` (settings and domains) | **added:** `get_short_link_settings`, `list_short_link_domains` |
| Change shorten default and UTM | admin (`WorkspacePolicy#update?`) | **added:** `update_link_settings` (admin only, same validation through the new `ShortLinks::SettingsUpdate`) | **added:** `update_short_link_settings` |
| Use an own domain | admin + `branded_short_links` | **added:** `update_link_settings` with `domain_id` refuses on Free with the upgrade message | **added:** same, through the API |
| Add, check or remove a domain | admin + `branded_short_links` | follow-up: the avatar points to Settings > Links (DNS steps need the UI) | **added:** `add_short_link_domain`, `check_short_link_domain`, `delete_short_link_domain` |
| Click stats | **added:** `GET short_links` (member), backed by `ShortLinks::Stats`. Clicks were recorded but nothing read them back. | **added:** `get_short_link_clicks` | **added:** `list_short_links` |
| Shorten links in a post | `Social::Composer` (`link_settings`) | had: posts use the workspace default; drafts keep their own setting | **added:** `create_social_post` takes `link_settings` |
| Per-post UTM (PR 257) | `link_settings.utm` on posts and drafts (`ShortLinks::Plan::PERMITTED`) | follow-up | **added:** `create_social_post` takes `link_settings.utm` |

## 5. Studio (PR 253), plan `studio` + module `studio`

| Capability | API gate | Avatar | MCP |
|---|---|---|---|
| List and read templates | module + plan + member | **added:** `get_studio_templates`, `get_studio_template` (fields to fill) | **added:** `list_studio_templates`, `get_studio_template` |
| Make a template from an image | module + plan + member + AI quota | **added:** `create_studio_template` from a Library image (`asset_id`) | **added:** `create_studio_template` from a local image (`file_path`) |
| Fill a template | module + plan + AI quota | **added:** `suggest_studio_copy` (values for each field, plus the editor link) | **added:** `suggest_studio_copy` |
| Rename, delete, copy, retry | module + plan + owner/admin for writes | follow-up | **added:** `update_studio_template`, `delete_studio_template`, `duplicate_studio_template`, `retry_studio_template` |
| Export the image | module + plan; the browser draws it, or the server does (`renders/draw`, `Studio::Draw`) | **added:** `create_studio_image` (server-drawn, saved to the Library, optional draft; `feed_item_id` fills the feed-bound layers from an RSS item) | **added:** `create_studio_image` (server-drawn; works on the hosted server; `feed_item_id` the same), `save_studio_render` for a PNG the caller already has, `list_studio_renders` |
| Design a template from a description | module + plan + member + AI quota (`studio_design`, one request) | **added:** `design_studio_template` | **added:** `generate_studio_template` |
| Start a blank template for the layer editor | module + plan + member | **added:** `create_blank_studio_template` | **added:** `create_blank_studio_template`; `update_studio_template` sets its layers |
| Import a Figma frame | module + plan + member + that member's Figma sign-in (`figma_connections`) | **added:** `import_figma_studio_template` (the sign-in itself is done on the Studio page) | **added:** `import_studio_template_from_figma`, `get_figma_connection`, `get_figma_connect_link`, `disconnect_figma` |
| Image for agent-written posts | module `ai-agents` + Studio's module and plan + AI quota (one request per author) | **added:** `write_posts_with_agents` takes `image` (`freeform` or `template`) and `image_template_id` | **added:** `start_agent_run` takes `image` and `image_template_id`; `get_agent_run`, `list_agent_runs` |

## 6. Library (PR 254), no plan gate

| Capability | API gate | Avatar | MCP |
|---|---|---|---|
| See sizes, covers, thumbnails, link previews | member | **added:** `get_assets` lists main assets with `sizes`, `thumbnail_url`, `preview_status`, dimensions and duration | had through `get_asset`/`list_assets` (serializer fields); `list_assets` now documents the `image,video` list |
| Merge, split, make main | `AssetPolicy#update?` | follow-up | **added:** `merge_asset_sizes`, `split_asset_size`, `make_main_asset_size` |
| Size per network | `Draft#version_for` → `Assets::SizeChoice` | **added:** `linkedin_direct_post` and an explicit `media_asset_id` on `publish_draft` send the size that fits the network. Drafts already did. | **added:** `create_social_post` with `fit_media_sizes: true` (new `social_posts` parameter) picks per network |
| Link image | member | n/a | **added:** `fetch_link_image` |

## 7. Free plan sign-off (PR 255)

Merged in `e2d083b`. Nothing to add: `Social::PostRules` counts the sign-off in the length check that `Social::Composer#check` runs for the avatar and the API, so a post the line makes too long is refused with `Signoff.too_long_message` on both surfaces. Only Free posts get the line, and today Free reaches neither surface. If the avatar opens to Free, its preview should show the line (follow-up 1).

## 8. Prospecting enrich (PR 256), module `prospecting` + plan `pixel_tracking`

| Capability | API gate | Avatar | MCP |
|---|---|---|---|
| Enrich a visitor | refuses with `ENRICHMENT_UNAVAILABLE` (422) | **added:** `get_visitor_sessions` says enrichment is not connected, so the avatar never claims it. It also now checks the module flag and plan, as the REST endpoint does. | **added:** `list_visitor_sessions`, `get_visitor_session` and `get_visitor_stats` say the same, and name the plan and module they need. No enrich tool, since it can only refuse. |

## 9. Studio RSS fields

Being built on `ej/feat/studio-rss-fields`, not merged. Follow-up.

## 10. Comment to DM, module `comment_campaigns`

| Capability | API gate | Avatar | MCP |
|---|---|---|---|
| Read campaigns and the people in one | `CommentCampaignPolicy` (member) | `get_comment_campaigns`, `get_comment_campaign_people` | `list_comment_campaigns`, `get_comment_campaign`, `list_comment_campaign_contacts` |
| Create or change one | admin, `CommentCampaigns::Editor` | `create_comment_campaign`, `update_comment_campaign`. A change turns a running campaign off. | Same names. A change to a running campaign applies at once, as in the app. |
| Turn one on | admin, plus the campaign's own checks | `enable_comment_campaign` shows every message and waits for "confirm" | `enable_comment_campaign`, marked as sending to the public |
| Turn one off | admin | `disable_comment_campaign` | `disable_comment_campaign` |
| List an account's recent posts | admin | `get_comment_campaign_posts` | `list_comment_campaign_posts` |
| Delete one, with its people | admin | left out: done in the app | `delete_comment_campaign` |

## Follow-ups

1. **Sign-off (PR 255):** show the line in avatar previews if the avatar opens to Free plans.
2. **Per-post UTM (PR 257):** let the avatar set a post's own UTM values (the MCP has it).
3. **Studio RSS fields:** expose feed-item filling once merged.
4. **Studio export without a browser:** needs a server-side renderer. The same blocker is noted for RSS auto-drafts.
5. **Avatar:** add and verify a branded domain; merge or split video sizes; rename, delete or copy Studio templates.
6. **Legacy `Ai::AvatarTools`:** only one spec uses it. It still has the old tool set; remove it or keep it in step.

## Checks run

App, in Docker (ruby:3.4.1, postgres:16, CI env, ffmpeg and libvips):

- Full RSpec suite: 3032 examples, 0 failures.
- New specs: `spec/services/ai/avatar_tool_registry_feature_tools_spec.rb` (27), `spec/services/ai/avatar_tool_registry_publish_tools_spec.rb` (7), `spec/requests/api/v1/short_links_spec.rb` (5), two `fit_media_sizes` examples in `spec/requests/api/v1/social_posting_spec.rb`, and plan and module cases in `spec/services/ai/visitor_sessions_tool_spec.rb`. Each new tool or endpoint runs on Free and on Team.
- RuboCop: no offenses in the changed files. The only offense in the tree is the existing one in `spec/rails_helper.rb`.
- Brakeman: 0 warnings.

MCP:

- `npm test`: 26 tests pass, including `test/feature_tools.test.ts` (11) and the route check (164 tools against 359 routes). The route fixture was exported from this app worktree, so it includes `GET short_links`, which exists only on this branch until it merges.
- `npm run typecheck` and `npm run build` pass.
