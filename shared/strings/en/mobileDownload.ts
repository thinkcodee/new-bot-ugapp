import { APP_NAME } from '../../appIdentity'
import type { Strings } from '../../strings'

export const mobileDownload: Strings['mobileDownload'] = {
  entry: 'Download app',
  title: `Download ${APP_NAME}`,
  platform: 'Choose your phone platform',
  ios: {
    name: 'iPhone',
    scan: 'Scan with your iPhone camera to install via TestFlight.',
    channel: 'The iPhone beta is distributed through TestFlight.',
  },
  android: {
    name: 'Android',
    scan: 'Scan with your phone camera to download the APK from our site.',
    channel: 'The Android app comes as an APK from our website.',
  },
  qr: (platform) => `${platform} download QR code`,
  unavailable: 'Downloads are not open yet.',
  pair: 'Already installed? Pair now',
}
