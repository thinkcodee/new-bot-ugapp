import { useId } from 'react'
import type { MenuItem } from './ContextMenu'
import { Icon } from './Icon'
import { MenuButton } from './MenuButton'

interface Props {
  label: string
  value: string
  items: MenuItem[]
  disabled?: boolean
}

export function MenuField({ label, value, items, disabled }: Props) {
  const id = useId()
  return (
    <div className="flex flex-col gap-1.5">
      <label htmlFor={id} className="text-sm text-soft">
        {label}
      </label>
      <MenuButton
        id={id}
        disabled={disabled}
        menuLabel={label}
        aria-label={`${label} ${value}`}
        items={items}
        className="flex h-9 items-center justify-between rounded-md border border-line bg-surface px-3 text-sm focus-visible:ring-2 focus-visible:ring-accent disabled:opacity-40"
      >
        {value}
        <span className="text-muted">
          <Icon name="down" size={14} />
        </span>
      </MenuButton>
    </div>
  )
}
