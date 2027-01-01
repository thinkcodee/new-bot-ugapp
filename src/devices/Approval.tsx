import { useCallback, useMemo, useState } from 'react'
import type { Bot } from '../../shared/bot'
import { canSendToModel, MAX_MOBILE_THREADS, type MobileBridge, type MobileView } from '../../shared/mobile'
import { extraPermissions, type Permissions } from '../../shared/mobileSession'
import { strings } from '../../shared/strings'
import { Button, PrimaryButton } from '../ui/Button'
import { DevicePage } from './DevicePage'
import { GrantBots, GrantChoices, GrantPermissions, type GrantTab, sharedBots } from './GrantChoices'
import type { Phone } from './phoneStatus'

interface Props {
  request: NonNullable<MobileView['pending']>
  bots: MobileView['bots']
  roster: Bot[]
  target?: Phone
  isBusy?: boolean
  onBack?: () => void
  onAnswer: (value: Parameters<MobileBridge['answer']>[1]) => void
}

export function Approval({ request, bots, roster, target, isBusy, onBack, onAnswer }: Props) {
  const words = strings().devices.mobile
  const [tab, setTab] = useState<GrantTab>('bots')
  const [code, setCode] = useState('')
  const [selected, setSelected] = useState<ReadonlySet<string>>(() => new Set())
  const [checked, setChecked] = useState<Permissions>([])
  const choices = supportedPermissions(request, target)
  const available = choices.filter((choice) => request.recipient || (choice !== 'send' && choice !== 'handoff'))
  const permissions = available.filter((choice) => checked.includes(choice))
  const list = useMemo(() => (target ? sharedBots(bots, target.botIds) : bots), [bots, target])
  const allIds = useMemo(() => list.map((bot) => bot.id), [list])
  const botIds = useMemo(() => allIds.filter((id) => selected.has(id)), [allIds, selected])
  const toggleBot = useCallback(
    (id: string) => {
      setSelected(new Set(selected.has(id) ? botIds.filter((other) => other !== id) : [...botIds, id]))
    },
    [selected, botIds],
  )
  const isOverLimit = !request.canBatch && permissions.length > 0 && botIds.length > MAX_MOBILE_THREADS
  const reason = isOverLimit
    ? words.tooManyBots(botIds.length, MAX_MOBILE_THREADS)
    : !botIds.length
      ? words.chooseBot
      : code.length !== 6
        ? words.enterCode
        : null
  const isRecipientVisible = canSendToModel(tab === 'permissions' ? choices : permissions)
  const recipient = request.recipient ?? (target ? words.remoteNoModel : words.noModel)
  const hasAllBots = botIds.length === allIds.length
  const hasAllPermissions = permissions.length === available.length
  const title = target ? words.requestRemote : request.canChoose ? words.requestAccess : words.request
  return (
    <DevicePage title={(target?.phone ?? request.phone) + ' ' + title} onBack={onBack}>
      <label className="flex min-h-[68px] shrink-0 flex-wrap items-center justify-between gap-3 rounded-xl border border-line bg-surface px-[15px] py-[9px] text-md font-medium">
        {words.codePrompt}
        <input
          className="h-[42px] w-[135px] min-w-0 rounded-md bg-canvas text-center font-mono text-xl font-semibold tracking-[4px] ring-1 ring-hover ring-inset placeholder:text-muted focus:ring-2 focus:ring-accent"
          aria-label={words.code}
          placeholder="······"
          inputMode="numeric"
          autoComplete="off"
          disabled={isBusy}
          value={code}
          onChange={(event) => setCode(event.target.value.replace(/\D/g, '').slice(0, 6))}
        />
      </label>
      <GrantChoices
        first="bots"
        tab={tab}
        botCount={botIds.length}
        permissionCount={permissions.length}
        onChange={setTab}
      />
      {isRecipientVisible && <bdi className="mb-1.5 shrink-0 text-xs wrap-anywhere text-soft">{recipient}</bdi>}
      {tab === 'bots' ? (
        <>
          <Caption
            label={allIds.length && !isBusy ? (hasAllBots ? words.clearAll : words.selectBots) : undefined}
            onClick={() => setSelected(new Set(hasAllBots ? [] : allIds))}
          >
            {words.botHint}
          </Caption>
          <GrantBots bots={list} roster={roster} checked={selected} isDisabled={isBusy} onToggle={toggleBot} />
        </>
      ) : (
        <>
          <Caption
            label={
              available.length && !isBusy ? (hasAllPermissions ? words.clearAll : words.selectPermissions) : undefined
            }
            onClick={() => setChecked(hasAllPermissions ? [] : available)}
          >
            {choices.length ? words.permissionHint : target && request.canChoose ? words.remoteNames : words.choose}
          </Caption>
          <GrantPermissions
            choices={choices}
            enabled={isBusy ? [] : available}
            checked={permissions}
            onToggle={(choice) =>
              setChecked(
                !permissions.includes(choice)
                  ? [...permissions, choice]
                  : choice === 'read'
                    ? []
                    : permissions.filter((item) => item !== choice),
              )
            }
          />
        </>
      )}
      <div className="mt-3.5 flex shrink-0 flex-wrap items-center justify-end gap-2 border-t border-line pt-3.5 [&_button]:min-h-[35px] [&_button]:font-medium">
        <small
          id="mobile-approval-hint"
          role="status"
          data-error={isOverLimit || undefined}
          className="mr-auto min-w-0 flex-1 basis-[140px] text-xs leading-normal text-soft data-error:text-danger max-[740px]:basis-full"
        >
          {reason ?? words.grant(botIds.length, permissions.length)}
        </small>
        <Button disabled={isBusy} onClick={() => onAnswer(null)}>
          {words.deny}
        </Button>
        <PrimaryButton
          aria-describedby="mobile-approval-hint"
          disabled={isBusy || reason !== null}
          onClick={() => onAnswer({ code, botIds, ...(permissions.length ? { permissions } : {}) })}
        >
          {target ? words.approveRemote : permissions.length ? words.approve : words.allow}
        </PrimaryButton>
      </div>
    </DevicePage>
  )
}

function supportedPermissions(request: Props['request'], target: Props['target']) {
  const supported: Exclude<Permissions[number], 'execute'>[] = []
  if (!request.canChoose) return supported
  supported.push('read', 'send', 'stopReply', 'stopTask', 'decide')
  if (request.canHandoff) supported.push('handoff')
  if (request.canWork) supported.push(...extraPermissions)
  return target ? supported.filter((choice) => target.permissions?.includes(choice)) : supported
}

interface CaptionProps {
  children: string
  label?: string
  onClick: () => void
}

function Caption({ children, label, onClick }: CaptionProps) {
  return (
    <div className="mb-1.5 flex shrink-0 items-center gap-2.5 text-xs leading-[1.45] text-soft">
      <span>{children}</span>
      {label && (
        <button
          type="button"
          className="ml-auto min-h-[30px] shrink-0 rounded-sm px-2 py-[5px] text-sm font-medium text-accent"
          onClick={onClick}
        >
          {label}
        </button>
      )}
    </div>
  )
}
