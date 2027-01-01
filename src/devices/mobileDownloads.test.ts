import { afterEach, expect, it, vi } from 'vitest'
import { mobileDownloads } from './mobileDownloads'

afterEach(() => {
  vi.unstubAllEnvs()
})

it('uses the public TestFlight invitation and Android download page by default', () => {
  vi.stubEnv('VITE_NEWBOT_IOS_DOWNLOAD_URL', undefined)
  vi.stubEnv('VITE_NEWBOT_ANDROID_DOWNLOAD_URL', undefined)
  expect(mobileDownloads()).toEqual({
    ios: 'https://testflight.apple.com/join/cmEG8mfk',
    android: 'https://www.newbot.app/m/android/',
  })
})

it('keeps the two public installation pages separate', () => {
  const ios = 'https://example.org/m/ios/'
  const android = 'https://example.org/m/android/'
  vi.stubEnv('VITE_NEWBOT_IOS_DOWNLOAD_URL', ios)
  vi.stubEnv('VITE_NEWBOT_ANDROID_DOWNLOAD_URL', android)
  expect(mobileDownloads()).toEqual({ ios, android })
})

it.each(['', 'NB1 invitation', 'http://example.org/', 'https://user:test@example.org/', 'https://'])(
  'hides the download code for an invalid installation page (%s)',
  (invalid) => {
    vi.stubEnv('VITE_NEWBOT_IOS_DOWNLOAD_URL', invalid)
    vi.stubEnv('VITE_NEWBOT_ANDROID_DOWNLOAD_URL', invalid)
    expect(mobileDownloads()).toStrictEqual({ ios: undefined, android: undefined })
  },
)
