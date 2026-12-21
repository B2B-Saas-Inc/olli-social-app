# Threads, Bluesky and YouTube publishing

Connect each destination under **Settings → Integrations → Social accounts**. Select it in Compose, edit its network tab and choose **Publish now** or schedule it. Calendar shows one event per destination. Invalid input rejects the entire submission before any event is queued. These connections grant publishing access, not inbox access. Use the web composer for these three networks; the assistant’s publishing tools still support LinkedIn, X, Facebook and Instagram only.

## Operator setup

Apply the `20261206200000` migration before running the new web and worker code. Use the existing API host and register the exact HTTPS callback path below. Store secrets in the deployment's existing secret manager. Do not commit values. The app credentials below turn a provider on for every workspace; any user can then connect their own account. There is no per-account allowlist. Remove a provider's credentials to stop new connections and sends. Until Google or Meta approves Olli's app, only that platform's test users or app roles can complete sign-in.

| Platform | App configuration | Identity and limits |
|---|---|---|
| Threads | `THREADS_APP_ID`, `THREADS_APP_SECRET`, `THREADS_REDIRECT_URI` ending in `/v1/integrations/threads/callback` | Separate Threads grant for basic profile and publishing. Other users need Advanced Access for both permissions. Text or one JPEG/PNG with optional alt text. Reconnect when the long-lived token expires. |
| Bluesky | `BLUESKY_CLIENT_ID` = public HTTPS URL of `/v1/integrations/bluesky/client-metadata`, `BLUESKY_REDIRECT_URI` ending in `/v1/integrations/bluesky/callback` | Bound to the PLC DID, not the mutable handle. Only Bluesky-hosted accounts are supported. Text, links and one image (up to 1,000,000 bytes). |
| YouTube | `YOUTUBE_CLIENT_ID`, `YOUTUBE_CLIENT_SECRET`, `YOUTUBE_REDIRECT_URI` ending in `/v1/integrations/youtube/callback` | Bound to the channel the user picks at sign-in. One MP4/MOV (up to 500 MB), explicit title and audience. Description follows shared copy until edited; blank means no description. Optional JPEG/PNG thumbnail up to 2 MB. |

YouTube defaults to private, but a post may be private, unlisted or public. Until Olli's Google project passes the YouTube API Services audit, Google locks public and unlisted uploads to private; the requested and observed visibility are both shown in Calendar. `YOUTUBE_PUBLIC_UPLOADS_APPROVED` is no longer read. Scheduling starts the upload; it does **not** promise a playable video at that time. Calendar distinguishes requested and observed visibility. After upload, processing continues separately from the 15-minute send timeout. A thumbnail warning keeps the video link; retry the thumbnail, not the video.

## Failure and acceptance

- **Threads:** a lost publish response never creates another post automatically. Check the profile if the original container was published but the post ID cannot be confirmed.
- **Bluesky:** retry checks the same record under the original DID; a handle change does not move the destination.
- **YouTube:** retry probes the protected upload session or checks the saved video ID. If the session expired and the outcome is unknown, check YouTube Studio before creating a new event.
- Roll out one provider at a time: Threads, then Bluesky, then YouTube. With test accounts, verify one immediate and one scheduled post. Check the resulting permalink, destination, and for YouTube the actual video title, multiline description, audience, private visibility and thumbnail in Studio. Mocked tests do not certify provider approval or production behavior.
