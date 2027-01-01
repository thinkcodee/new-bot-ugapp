import { APP_NAME } from '../../appIdentity'

export const mobileDownload = {
  entry: '下载 App',
  title: `下载 ${APP_NAME}`,
  platform: '选择手机系统',
  ios: {
    name: 'iPhone',
    scan: '用 iPhone 相机扫码，通过 TestFlight 安装。',
    channel: 'iPhone 版通过 TestFlight 邀请内测。',
  },
  android: {
    name: 'Android',
    scan: '用手机相机扫码，从官网下载 APK 安装。',
    channel: 'Android 版通过官网提供 APK 安装包。',
  },
  qr: (platform: string) => `${platform} 下载二维码`,
  unavailable: '暂未开放下载',
  pair: '已安装，去配对',
}
