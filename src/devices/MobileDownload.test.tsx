import { cleanup, render, screen } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { useState } from 'react'
import { afterEach, beforeEach, expect, it, vi } from 'vitest'
import { setLanguage } from '../../shared/language'
import { DownloadEntry, MobileDownload } from './MobileDownload'
import type { MobilePlatform } from './mobileDownloads'

beforeEach(() => {
  vi.stubEnv('VITE_NEWBOT_IOS_DOWNLOAD_URL', undefined)
  vi.stubEnv('VITE_NEWBOT_ANDROID_DOWNLOAD_URL', undefined)
})

afterEach(() => {
  vi.unstubAllEnvs()
  cleanup()
  setLanguage('zh')
})

function openDownload() {
  const user = userEvent.setup()
  const onPair = vi.fn()
  function Guide() {
    const [platform, setPlatform] = useState<MobilePlatform>('ios')
    return <MobileDownload platform={platform} onPlatform={setPlatform} onPair={onPair} />
  }
  render(<Guide />)
  return { user, onPair }
}

it('opens the download guide from the app entry', async () => {
  const onClick = vi.fn()
  render(<DownloadEntry onClick={onClick} />)
  await userEvent.setup().click(screen.getByRole('button', { name: '下载 App' }))
  expect(onClick).toHaveBeenCalledOnce()
})

it('keeps pairing available when Android downloads are explicitly paused', async () => {
  vi.stubEnv('VITE_NEWBOT_ANDROID_DOWNLOAD_URL', '')
  const { user, onPair } = openDownload()
  expect(screen.getByRole('heading', { name: '下载 NewBot' })).toBeVisible()
  expect(screen.getByRole('button', { name: 'iPhone', pressed: true })).toBeVisible()
  expect(screen.getByRole('status')).toHaveTextContent('用 iPhone 相机扫码，通过 TestFlight 安装。')
  expect(screen.getByRole('img', { name: 'iPhone 下载二维码' })).toBeVisible()
  await user.click(screen.getByRole('button', { name: 'Android' }))
  expect(screen.getByRole('status')).toHaveTextContent(/APK.*暂未开放下载/)
  expect(screen.queryByRole('img')).not.toBeInTheDocument()
  expect(onPair).not.toHaveBeenCalled()
  await user.click(screen.getByRole('button', { name: '已安装，去配对' }))
  expect(onPair).toHaveBeenCalledOnce()
})

it('shows only the selected platform’s download code and instructions by default', async () => {
  const { user, onPair } = openDownload()
  expect(screen.getByRole('img', { name: 'iPhone 下载二维码' })).toBeVisible()
  expect(screen.getByRole('status')).toHaveTextContent('用 iPhone 相机扫码，通过 TestFlight 安装。')
  await user.click(screen.getByRole('button', { name: 'Android' }))
  expect(screen.getByRole('img', { name: 'Android 下载二维码' })).toBeVisible()
  expect(screen.queryByRole('img', { name: /iPhone/ })).not.toBeInTheDocument()
  expect(screen.getByRole('status')).toHaveTextContent('用手机相机扫码，从官网下载 APK 安装。')
  expect(screen.queryByText(/暂未开放下载|预览安装过程|如何更新手机 App/)).not.toBeInTheDocument()
  expect(onPair).not.toHaveBeenCalled()
})

it('does not reuse the other platform’s link if only one download has opened', async () => {
  setLanguage('en')
  vi.stubEnv('VITE_NEWBOT_IOS_DOWNLOAD_URL', '')
  vi.stubEnv('VITE_NEWBOT_ANDROID_DOWNLOAD_URL', 'https://example.org/android/')
  const { user } = openDownload()
  expect(screen.queryByRole('img')).not.toBeInTheDocument()
  await user.click(screen.getByRole('button', { name: 'Android' }))
  expect(screen.getByRole('img', { name: 'Android download QR code' })).toBeVisible()
  await user.click(screen.getByRole('button', { name: 'iPhone' }))
  expect(screen.queryByRole('img')).not.toBeInTheDocument()
})

it('prevents another pairing request while the first one is in progress', async () => {
  const onPair = vi.fn()
  render(<MobileDownload platform="ios" onPlatform={vi.fn()} onPair={onPair} disabled />)
  await userEvent.setup().click(screen.getByRole('button', { name: '已安装，去配对' }))
  expect(onPair).not.toHaveBeenCalled()
})
