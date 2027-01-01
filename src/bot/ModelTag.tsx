import { Icon } from '../ui/Icon'

/** The model a task, routine or flow is set to, where its row says what it runs on: no tag means the 后台任务 row's. */
export function ModelTag({ model }: { model: string }) {
  return (
    <span className="mt-1 flex max-w-full items-center gap-1 self-start rounded-sm bg-bubble py-0.5 pr-1.5 pl-1 text-xs text-soft">
      <Icon name="cube" size={13} />
      <span className="truncate font-mono">{model}</span>
    </span>
  )
}
