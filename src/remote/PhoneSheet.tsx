import type { ReactNode } from 'react'
import { Dialog } from '../ui/Dialog'

interface Props {
  title: string
  onClose: () => void
  children: ReactNode
}

/** The bot's panel on a phone: a sheet over the lower part of the screen; a tap above it closes it. */
export function PhoneSheet({ title, onClose, children }: Props) {
  return (
    <Dialog
      labelledBy="phone-sheet-title"
      onClose={onClose}
      // 嵌套关系由 Dialog 自身从上下文读出（EnclosingPresenceId），不再由调用方标记
      isSheet
      className="mx-0 mt-auto mb-0 flex h-[88dvh] max-h-none w-full max-w-none flex-col overflow-hidden rounded-t-2xl bg-canvas"
    >
      <h2 id="phone-sheet-title" className="sr-only">
        {title}
      </h2>
      <div className="min-h-0 flex-1">{children}</div>
    </Dialog>
  )
}
