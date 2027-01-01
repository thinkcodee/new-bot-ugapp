import { strings } from '../../shared/strings'
import { Icon } from '../ui/Icon'
import type { MobilePlatform } from './mobileDownloads'
import { PhoneDiagram } from './PhoneDiagram'
import { DeviceHelp } from './PhoneList'

interface Props {
  step: number
  platform: MobilePlatform
  onPair: () => void
  onDownload: () => void
}

export function PairingGuide({ step, platform, onPair, onDownload }: Props) {
  const { deviceManager: words, mobileDownload } = strings()
  const steps = [mobileDownload.entry, words.stepPair, words.stepApprove]
  return (
    <>
      <div className="min-h-0 flex-1 overflow-auto max-[650px]:overflow-visible">
        <div className="pt-[29px] pb-[31px] max-[650px]:hidden [@media(max-height:644px)]:pt-2 [@media(max-height:644px)]:pb-4">
          <div className="[zoom:.57]">
            <PhoneDiagram connection="pair" isAndroid={platform === 'android'} />
          </div>
        </div>
        <ol className="relative grid gap-[9px] before:absolute before:inset-y-6 before:left-[23px] before:w-px before:bg-ink/8 max-[650px]:grid-cols-3 max-[650px]:gap-0.5 max-[650px]:before:hidden">
          {steps.map((label, index) => {
            const content = (
              <>
                <span className="relative grid size-[23px] shrink-0 place-items-center rounded-full bg-side text-xs font-medium ring-1 ring-ink/15 ring-inset group-aria-[current=step]:bg-ink group-aria-[current=step]:text-canvas group-aria-[current=step]:ring-0 group-data-done:bg-hover group-data-done:ring-0 max-[650px]:size-[18px]">
                  {step > index ? <Icon name="check" size={16} /> : index + 1}
                </span>
                {label}
              </>
            )
            const props = {
              'aria-current': step === index ? ('step' as const) : undefined,
              'data-done': step > index || undefined,
              className:
                'group relative flex min-h-12 items-center gap-3 rounded-md px-3 py-[9px] text-left text-md text-soft aria-[current=step]:bg-hover aria-[current=step]:font-medium aria-[current=step]:text-ink max-[650px]:min-h-9 max-[650px]:justify-center max-[650px]:gap-1 max-[650px]:px-1 max-[650px]:text-xs',
            }
            return (
              <li key={label} className="grid">
                {index === step || index === 2 ? (
                  <div {...props}>{content}</div>
                ) : (
                  <button {...props} type="button" onClick={index === 0 ? onDownload : onPair}>
                    {content}
                  </button>
                )}
              </li>
            )
          })}
        </ol>
      </div>
      <DeviceHelp isGuide label={words.help}>
        <p>{words.camera}</p>
        <p>{words.network}</p>
        <p>{words.noCamera}</p>
      </DeviceHelp>
    </>
  )
}
