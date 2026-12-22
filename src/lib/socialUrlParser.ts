interface ParsedSocialUrl {
  platform: string
  postId: string
}

const PARSERS: Array<{
  platform: string
  patterns: RegExp[]
  extract: (match: RegExpMatchArray) => string | null
}> = [
  {
    platform: 'linkedin',
    patterns: [
      /linkedin\.com\/(?:posts|feed\/update)\/.*?activity[:-](\d+)/,
      /linkedin\.com\/feed\/update\/urn:li:activity:(\d+)/,
    ],
    extract: (m) => m[1] ?? null,
  },
  {
    platform: 'twitter',
    patterns: [
      /(?:twitter\.com|x\.com)\/[^/]+\/status\/(\d+)/,
    ],
    extract: (m) => m[1] ?? null,
  },
  {
    platform: 'facebook',
    patterns: [
      /facebook\.com\/[^/]+\/posts\/([^/?]+)/,
      /facebook\.com\/permalink\.php\?.*?story_fbid=(\d+)/,
    ],
    extract: (m) => m[1] ?? null,
  },
  {
    platform: 'threads',
    patterns: [
      /threads\.(?:net|com)\/@[^/]+\/post\/([A-Za-z0-9_-]+)/,
    ],
    extract: (m) => m[1] ?? null,
  },
  {
    // The full link is kept as the id: Olli resolves the handle to an
    // at:// address when someone acts on it.
    platform: 'bluesky',
    patterns: [
      /^https:\/\/bsky\.app\/profile\/[^/]+\/post\/[a-z0-9]+/,
    ],
    extract: (m) => m[0] ?? null,
  },
  {
    platform: 'instagram',
    patterns: [
      /instagram\.com\/(?:p|reel)\/([A-Za-z0-9_-]+)/,
    ],
    extract: (m) => m[1] ?? null,
  },
  {
    platform: 'reddit',
    patterns: [
      /^https:\/\/(?:\w+\.)?reddit\.com\/(?:(?:r|user)\/[^/]+\/)?comments\/([a-z0-9]+)/,
    ],
    extract: (m) => m[1] ?? null,
  },
]

export function parseSocialUrl(url: string): ParsedSocialUrl | null {
  if (!url) return null

  for (const parser of PARSERS) {
    for (const pattern of parser.patterns) {
      const match = url.match(pattern)
      if (match) {
        const postId = parser.extract(match)
        if (postId) {
          return { platform: parser.platform, postId }
        }
      }
    }
  }

  return null
}
