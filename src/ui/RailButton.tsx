import type { ReactNode } from 'react'
import { Icon, type IconName } from './Icon'

interface RailButtonProps {
  icon: IconName
  children?: ReactNode
  label: string
  isExpanded?: boolean
  popup?: 'dialog'
  onClick: () => void
}

/** An icon button whose name shows in a bubble to its right once the pointer rests on it, or keyboard focus lands on it. */
export function RailButton({ icon, label, isExpanded, popup, onClick, children }: RailButtonProps) {
  return (
    <span className="group/tip relative grid shrink-0">
      <button
        type="button"
        aria-label={label}
        aria-expanded={isExpanded}
        aria-haspopup={popup}
        onClick={onClick}
        className="relative grid size-11 place-items-center rounded-lg text-soft aria-[haspopup=dialog]:aria-expanded:bg-hover aria-[haspopup=dialog]:aria-expanded:text-ink"
      >
        <Icon name={icon} size={22} />
        {children}
      </button>
      <span
        aria-hidden
        className="pointer-events-none absolute top-1/2 left-full z-20 ml-2 -translate-y-1/2 rounded-md bg-ink px-2 py-1 text-xs whitespace-nowrap text-canvas opacity-0 shadow-pop transition-opacity duration-150 group-hover/tip:opacity-100 group-hover/tip:delay-500 group-has-[:focus-visible]/tip:opacity-100"
      >
        {label}
      </span>
    </span>
  )
}
