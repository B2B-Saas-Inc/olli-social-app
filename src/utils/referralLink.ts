// The mobile app builds the same link.
const SIGNUP_URL = 'https://app.ollisocial.com/signup'

export function buildReferralLink(workspace: { slug: string } | null | undefined): string {
  return workspace ? `${SIGNUP_URL}?ref=${encodeURIComponent(workspace.slug)}` : SIGNUP_URL
}
