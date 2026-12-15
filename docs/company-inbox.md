# Company inbox

**Inbox → Company** is a workspace inbox, not a mirror of team members’ personal accounts. Reviewers can see recent private conversations and public interactions for their assigned company accounts. Responders can also send text from the receiving account. The existing personal LinkedIn inbox stays separate.

| Network | This branch |
| --- | --- |
| Facebook Pages | Signed Meta notifications wake a pull of the selected Page’s inbox. Requires a Page token, approved messaging task/subscription and `pages_messaging`. |
| Instagram professional | Uses the selected organization account and existing Facebook Graph login flow. Requires validated token compatibility, subscription and `instagram_manage_messages`; leave off if the app needs a different login flow. |
| X | Polls the designated company account’s user-context DM events. The owning workspace admin can reauthorize that account for `dm.read` and, separately, `dm.write`. Normal publishing sign-in does not request either. Only two-person conversation IDs are supported. No initial reply on X without a confirmed company outbound message in retained history. |
| LinkedIn Pages | Admins can open the selected numeric Page on LinkedIn and select Inbox. No Page DM sync or send without a documented partner grant. Never uses member inbox credentials. |
| Bluesky | One-to-one DMs via the account’s signed PDS session and chat proxy. Requires transition:chat.bsky (a combined chat grant); the separate Olli write allowlist still applies. No groups or requests. |
| Threads | Public mentions and replies on posts from the last seven days, including nested replies. Each incoming post is a separate reply target. Requires threads_read_replies and threads_manage_mentions; publishing also needs threads_manage_replies and threads_content_publish. No DMs. |
| YouTube | Public video comments and their replies, grouped by top-level comment. Replies go to that parent, not an individual viewer. Requires youtube.readonly and, for replies, youtube.force-ssl. No live chat or DMs. |

## Before enabling any real account

1. Verify the provider app approval, exact account identity, permitted retention period, API version, history, send limits and token type with designated test accounts. Do not enable the feature for a customer to test it. Nothing here registers a live webhook or changes provider grants.
2. Apply the database migration before running the new code. Both workspace flags, `social_inbox` and `company_social_inbox`, must be enabled. Leave the new flag off by default.
3. `COMPANY_DM_READ_ACCOUNTS` is a comma-separated list of exact **SocialAccount UUIDs**, not workspace IDs, platform names or handles. `COMPANY_DM_WRITE_ACCOUNTS` is a separate allowlist; it grants nothing without read access. For Meta, verify the login configuration, grant, Page task and subscription. The raw-signature callback is `/v1/webhooks/company_inbox/meta` (GET challenge: `COMPANY_DM_META_VERIFY_TOKEN`; POST: existing Meta app secret). For X, use the mailbox-specific reauthorization prompt. Do not broaden personal publishing permissions.
4. For Bluesky, Threads and YouTube the owner must mark the profile **Company** in Settings (this also makes it a company publishing destination) and an admin must select it. The owning admin can then request missing scopes from the mailbox card. Verify the provider grant before enabling read/write. Ordinary sign-in does not request inbox-only scopes. Check provider quotas before rollout; YouTube pages replies per parent and stops paging top-level results after crossing the retention window, so newer replies on older comments may be missed.
5. In **Accounts and sync status**, the workspace admin confirms the company identity and assigns active reviewers and responders. Even admins need an explicit review grant to read message history. The same provider identity cannot be opted into two workspaces. Verify one synthetic incoming message; verify a single private outgoing reply independently before customer rollout.
6. Disconnect the mailbox to purge cached threads, messages and local access assignments. Removing read approval blocks access and the periodic sweep purges the mailbox. Disabling the workspace feature stops access but is not a substitute for deletion. Keep backup expiry, event logging and provider-specific deletion obligations in the release checklist.

## Behavior and limits

- A five-minute sweep schedules bounded reconciliation; each job commits up to eight pages, one page and checkpoint at a time. The UI shows the last successful full pass or a delayed status. Ingestion and history are limited to seven days; old content is swept from the database. Outages beyond this window cannot be backfilled. No claim of complete native-inbox coverage.
- Text is encrypted in storage. Attachments are placeholders, not downloaded. Meta imports only the inbox folder and verified one-to-one participants; groups and pending requests are not supported. A local read marker affects only the reviewing teammate, not provider receipts.
- Meta replies close 24 hours after the latest inbound message. All replies require an explicit click, a client request UUID and a fresh permission check. A confirmed reply indicates provider acceptance, not delivery or reading. A provider send refusal (403) clears responder assignments without deleting readable history. Verify the write grant before restoring them. Sync echoes merge by provider ID. If a write times out or a worker dies after reservation, inspect the native conversation: no automated resend or text-based guess. The conversation remains send-blocked while its ambiguous attempt is retained.
- The rollout still needs real provider-specific verification (including deletions, request folders and rate limits) and signed-in browser acceptance. Do not enable an unverified capability.

## Local checks

Use the project’s disposable test environment. Run `ruby test/company_dm_contract_test.rb`, `bundle exec rspec spec/requests/api/v1/company_inbox_spec.rb spec/requests/api/v1/integrations/social_oauth_spec.rb`, `bundle exec rspec spec/services/company_inbox_adapters_spec.rb spec/services/company_inbox_networks_spec.rb`, and the existing frontend build and test scripts. Fixtures use synthetic text; no live provider credentials are needed.
