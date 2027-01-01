import { z } from 'zod'

const TESTFLIGHT_URL = 'https://testflight.apple.com/join/cmEG8mfk'
const ANDROID_DOWNLOAD_URL = 'https://www.newbot.app/m/android/'

const DownloadPage = z
  .url({ protocol: /^https$/, hostname: z.regexes.domain, normalize: true })
  .max(512)
  .transform((value) => {
    const url = new URL(value)
    return url.username || url.password ? undefined : url.href
  })
  .optional()

export function mobileDownloads() {
  return {
    ios: DownloadPage.safeParse(import.meta.env.VITE_NEWBOT_IOS_DOWNLOAD_URL ?? TESTFLIGHT_URL).data,
    android: DownloadPage.safeParse(import.meta.env.VITE_NEWBOT_ANDROID_DOWNLOAD_URL ?? ANDROID_DOWNLOAD_URL).data,
  }
}

export type MobilePlatform = keyof ReturnType<typeof mobileDownloads>
