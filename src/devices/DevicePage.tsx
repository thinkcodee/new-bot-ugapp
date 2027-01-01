import type { ReactNode } from 'react'
import { strings } from '../../shared/strings'
import { IconButton } from '../ui/IconButton'

interface Props {
  title: string
  onBack?: () => void
  children: ReactNode
}

export function DevicePage({ title, onBack, children }: Props) {
  return (
    <section className="flex h-full flex-col overflow-y-auto px-[29px] pt-[26px] pb-[22px] max-[740px]:px-4 max-[650px]:py-4">
      <div className="mb-2 flex shrink-0 min-h-[29px] items-center gap-2 pr-5 max-[650px]:pr-0">
        {onBack && (
          <IconButton
            icon="arrowLeft"
            iconSize={18}
            label={strings().deviceManager.back}
            onClick={onBack}
            className="-ml-[7px]"
          />
        )}
        <h2 className="min-w-0 truncate text-lg leading-[1.6] font-semibold" title={title}>
          {title}
        </h2>
      </div>
      {children}
    </section>
  )
}
