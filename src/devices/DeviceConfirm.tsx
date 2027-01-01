import { strings } from '../../shared/strings'
import { Dialog } from '../ui/Dialog'

interface Props {
  title: string
  body: string
  confirmLabel: string
  isPositive?: boolean
  onConfirm: () => void
  onClose: () => void
}

export function DeviceConfirm({ title, body, confirmLabel, isPositive, onConfirm, onClose }: Props) {
  return (
    <Dialog
      labelledBy="device-confirm"
      onClose={onClose}
      className="max-h-[90vh] w-[min(390px,92vw)] overflow-auto rounded-2xl bg-surface"
    >
      <div className="p-6">
        <h2 id="device-confirm" className="text-lg font-semibold wrap-anywhere">
          {title}
        </h2>
        <p className="mt-2 text-md leading-relaxed wrap-anywhere text-soft">{body}</p>
        <div className="mt-6 flex flex-wrap justify-end gap-2 text-sm font-medium">
          <button
            type="button"
            autoFocus
            onClick={onClose}
            className="min-h-[34px] min-w-[72px] rounded-md border border-line px-3"
          >
            {strings().ui.cancel}
          </button>
          <button
            type="button"
            data-positive={isPositive || undefined}
            onClick={() => {
              onConfirm()
              onClose()
            }}
            className="min-h-[34px] min-w-[72px] rounded-md bg-danger px-3.5 text-white data-positive:bg-accent"
          >
            {confirmLabel}
          </button>
        </div>
      </div>
    </Dialog>
  )
}
