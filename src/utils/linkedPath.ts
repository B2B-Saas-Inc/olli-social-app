const KEY = 'olli_linked_path'

// A link sent from outside the app names its workspace, which makes it a place
// worth returning to after signing in. A page someone signed out of has already
// dropped the parameter, so the next sign-in is not sent back there.
export function rememberLinkedPath({ pathname, search }: { pathname: string; search: string }): void {
  if (new URLSearchParams(search).has('workspace')) sessionStorage.setItem(KEY, `${pathname}${search}`)
}

export function takeLinkedPath(): string | null {
  const path = sessionStorage.getItem(KEY)
  sessionStorage.removeItem(KEY)
  return path
}

// A page that must be returned to after signing in whatever its parameters,
// such as an agent's request for access.
export function rememberPath(path: string): void {
  sessionStorage.setItem(KEY, path)
}
