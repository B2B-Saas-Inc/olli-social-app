// Where people get the Olli Social mobile app. Set VITE_IOS_APP_URL and
// VITE_ANDROID_APP_URL at build time once each store listing is public; until
// then a store shows as coming soon and the marketing page carries the details.
export const MOBILE_APP_PAGE_URL = 'https://ollisocial.com/product/mobile-app'

type Env = Record<string, string | undefined>

export interface MobileAppStore {
  id: 'ios' | 'android'
  name: string
  /** Where to get it, as it reads in a sentence: Google Play takes no "the". */
  availability: string
  device: string
  url: string | null
}

export function mobileAppStores(env: Env): MobileAppStore[] {
  const clean = (value: string | undefined) => (value?.trim().startsWith('https://') ? value.trim() : null)
  return [
    { id: 'ios', name: 'App Store', availability: 'On the App Store', device: 'iPhone', url: clean(env.VITE_IOS_APP_URL) },
    { id: 'android', name: 'Google Play', availability: 'On Google Play', device: 'Android', url: clean(env.VITE_ANDROID_APP_URL) },
  ]
}
