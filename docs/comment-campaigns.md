# Comment to DM campaigns

Someone comments a keyword on a Facebook Page or Instagram professional account's post, and Olli sends them a private message with a link. The screen is **Comment to DM** (`/comment-campaigns`), behind the `comment_campaigns` flag. Admins change campaigns; members can read them.

## What can be checked for one person

| Step | Instagram | Facebook Page |
| --- | --- | --- |
| Commented the keyword | Checked | Checked |
| Replied to the DM | Checked | Checked |
| Follows the account | Checked, but only after they reply (`is_user_follow_business`) | Not available |
| Liked the post | Not available: only a count | Asked only. Page reactions may name people, but this is unverified |
| Shared the post, or sent it to a friend | Not available | Not available |

Meta's [spam policy](https://transparency.meta.com/policies/community-standards/spam/) forbids requiring a like, share or follow before someone gets promised content. A step that is asked for, or a follow that is checked, therefore never keeps the link back. Someone who does not follow is asked once, and their next reply gets the link.

## How a message is sent

1. The signed callback `/v1/webhooks/company_inbox/meta` receives the comment. `CommentCampaigns::Intake` matches the words and drops them; only ids, the name and times are stored. A sweep every 10 minutes reads recent comments in case a notification was missed (the chosen posts, or the 10 newest when a campaign covers every post).
2. `CommentCampaigns::Messenger` sends the one private reply Meta allows per comment, within seven days of it. Each person gets a campaign once. A campaign for one post goes before one for every post.
3. With a reply step, their answer opens Meta's 24-hour window and the link follows. "Stop" or "unsubscribe" ends it.
4. The optional public reply under the comment can hold several wordings in braces, such as `{Sent|Just sent it}! Check your DMs.` One is picked at random for each comment, so the replies on a post don't all read the same. Groups can be nested. The private messages don't use this syntax.
5. A send Meta did not confirm is marked and never repeated. A rate limit puts it back in the queue.

Only top-level comments made after the campaign was turned on count.

## From the in-app agent and the MCP server

Both can list, create, change, turn on and turn off campaigns, read the people in one and list an account's recent posts, under the same flag, roles and checks as the screen (`CommentCampaigns::Editor`).

- **In-app agent** (`Ai::CommentCampaignTools`): turning one on shows every message under the reply and waits for the user to reply "confirm". A change to a campaign that is on turns it off, so new wording is always confirmed too. It cannot delete a campaign.
- **MCP server** (`olli-social-mcp`): calls the REST endpoints, including delete. Its tools tell the assistant to show the messages and get a yes before turning one on.

## Before turning it on for a real account

1. Meta app review: Advanced Access for `instagram_manage_comments` and `instagram_manage_messages` (Instagram), and `pages_messaging`, `pages_manage_metadata`, `pages_read_user_content` and `pages_manage_engagement` (Facebook). Add them to the login configurations, then reconnect the accounts.
2. In the Meta app's webhook settings, point Instagram (`comments`, `messages`) and Page (`feed`, `messages`) at the callback. `COMPANY_DM_META_VERIFY_TOKEN` must be set. Turning a campaign on subscribes the account itself.
3. Add the account's SocialAccount UUID, or the network's name once Meta approved the app for it, to `COMPANY_DM_WRITE_ACCOUNTS`. The company inbox reads the same list.
4. Turn on the `comment_campaigns` flag for the workspace.
5. Verify with a test account: the private reply, the reply step and the follow check. Meta does not document sending ordinary messages with the Instagram login type Olli uses, so this has only been tested against stand-in answers.
