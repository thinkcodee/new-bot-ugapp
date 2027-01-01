import { motion } from 'motion/react'
import { strings } from '../../shared/strings'
import appIcon from '../appIcon.webp'
import { PrimaryButton } from '../ui/Button'
import { Icon } from '../ui/Icon'
import { EASE_SWIFT } from '../ui/motion'
import { QrCode } from '../ui/QrCode'
import { Segmented } from '../ui/Segmented'
import { type MobilePlatform, mobileDownloads } from './mobileDownloads'

interface Props {
  platform: MobilePlatform
  onPlatform: (platform: MobilePlatform) => void
  onPair: () => void
  disabled?: boolean
}

export function MobileDownload({ platform, onPlatform, onPair, disabled }: Props) {
  const words = strings().mobileDownload
  const channel = words[platform]
  const page = mobileDownloads()[platform]
  const options = [
    { id: 'ios', label: words.ios.name, icon: 'apple' },
    { id: 'android', label: words.android.name, icon: 'android' },
  ] as const
  return (
    <div className="flex min-h-full flex-col items-center justify-center px-[30px] pt-7 pb-[22px] text-center max-[790px]:px-4 max-[650px]:py-4 [@media(max-height:690px)]:py-4">
      <h2 className="text-xl leading-[1.4] font-semibold tracking-tight">{words.title}</h2>
      <div className="mt-[18px] mb-6 flex w-[220px] max-w-full [@media(max-height:690px)]:mt-2.5 [@media(max-height:690px)]:mb-3.5 [&>div]:w-full [&_button]:flex-1 [&_button]:justify-center [&_button]:gap-[5px] [&_button]:aria-pressed:font-medium">
        <Segmented label={words.platform} value={platform} options={options} onChange={onPlatform} />
      </div>
      <motion.div
        key={platform}
        initial={{ opacity: 0.4, y: 3 }}
        animate={{ opacity: 1, y: 0 }}
        transition={{ duration: 0.16, ease: EASE_SWIFT }}
        data-available={page ? true : undefined}
        className="grid size-[180px] shrink-0 place-items-center rounded-md bg-surface p-2.5 data-available:bg-white [@media(max-height:690px)]:size-[155px] [&>svg]:size-full"
      >
        {page ? (
          <QrCode text={page} size={160} label={words.qr(channel.name)} />
        ) : (
          <span className="text-muted/35">
            <Icon name="tiles" size={108} />
          </span>
        )}
      </motion.div>
      <div role="status" className="mt-4 text-sm leading-[1.7] text-balance">
        {page ? channel.scan : channel.channel}
        {!page && <small className="mt-1 block text-xs leading-normal text-muted">{words.unavailable}</small>}
      </div>
      <div className="mt-[23px]">
        <PrimaryButton disabled={disabled} onClick={onPair}>
          {words.pair}
        </PrimaryButton>
      </div>
    </div>
  )
}

export function DownloadEntry({ onClick }: { onClick: () => void }) {
  return (
    <button
      type="button"
      onClick={onClick}
      className="mt-2 flex h-[38px] shrink-0 items-center gap-2.5 rounded-md px-3 text-md leading-[1.4] max-[826px]:gap-2 max-[650px]:mt-1 max-[650px]:h-8 max-[650px]:px-2 max-[650px]:text-sm"
    >
      <img src={appIcon} alt="" className="size-5 shrink-0 max-[650px]:size-[17px]" />
      {strings().mobileDownload.entry}
      <span className="ml-auto text-soft">
        <Icon name="tiles" size={17} />
      </span>
    </button>
  )
}
