import { AnimatePresence } from 'motion/react'
import { useState } from 'react'
import type { Bot } from '../../shared/bot'
import type { MobileBridge, MobileView } from '../../shared/mobile'
import type { Permissions } from '../../shared/mobileSession'
import { strings } from '../../shared/strings'
import { Button } from '../ui/Button'
import { Icon } from '../ui/Icon'
import { DeviceConfirm } from './DeviceConfirm'
import { DevicePage } from './DevicePage'
import { GrantBots, GrantChoices, GrantPermissions, type GrantTab, sharedBots } from './GrantChoices'
import type { Phone } from './phoneStatus'

interface Props {
  phone: Phone
  route: 'local' | 'remote'
  bots: MobileView['bots']
  roster: Bot[]
  bridge: MobileBridge
  isOn: boolean
  onBack: () => void
  onSetup: () => void
  onCommit: (action: () => Promise<void>, notice?: string) => void
}

export function PhoneAccess(props: Props) {
  const { phone, route } = props
  const [tab, setTab] = useState<GrantTab>('permissions')
  const grant = route === 'remote' ? phone.remote : phone
  if (!grant) return null
  const scope = JSON.stringify([grant.id, grant.botIds, grant.permissions, phone.permissions])
  return <AccessEditor key={scope} {...props} grant={grant} tab={tab} onTab={setTab} />
}

interface EditorProps extends Props {
  grant: Phone | NonNullable<Phone['remote']>
  tab: GrantTab
  onTab: (tab: GrantTab) => void
}

interface Change {
  title: string
  body: string
  confirmLabel: string
  isPositive?: boolean
  apply: () => Promise<void>
  notice?: string
}

function AccessEditor({
  phone,
  route,
  bots,
  roster,
  bridge,
  isOn,
  onBack,
  onSetup,
  onCommit,
  grant,
  tab,
  onTab,
}: EditorProps) {
  const words = strings().devices.mobile
  const [change, setChange] = useState<Change | null>(null)
  const isRemote = route === 'remote'
  const shared = sharedBots(bots, grant.botIds)
  const permissions = grant.permissions ?? []
  const ordinary = permissions.filter((item) => item !== 'execute')
  const local = phone.permissions?.filter((item) => item !== 'execute') ?? []
  const canGrant = local.some((choice) => !permissions.includes(choice))
  const hasExecution = permissions.includes('execute')
  const description =
    tab === 'bots'
      ? isRemote
        ? words.remoteRestrict
        : words.localBots
      : isRemote
        ? words.remotePermissions
        : words.restrictHint

  function removeBot(id: string) {
    const bot = shared.find((bot) => bot.id === id)
    if (!bot || !isRemote || shared.length <= 1) return
    setChange({
      title: words.removeBot,
      body: words.removeBotNotice(phone.phone, bot.name),
      confirmLabel: words.confirmRestrict,
      apply: () =>
        bridge.restrict(
          grant.id,
          permissions,
          grant.botIds.filter((other) => other !== id),
        ),
      notice: words.removedBot,
    })
  }

  function restrict(choice: Exclude<Permissions[number], 'execute'>) {
    const next =
      choice === 'read'
        ? []
        : permissions.filter((item) => item !== choice && !(choice === 'send' && item === 'execute'))
    const warning =
      choice === 'read'
        ? words.removeAll
        : words.removePermission(words[choice]) + (choice === 'send' ? words.removeSend : '')
    setChange({
      title: words.restrict,
      body: warning + (isRemote ? words.remoteOnly : words.alsoRemote),
      confirmLabel: words.confirmRestrict,
      apply: () => bridge.restrict(grant.id, next),
      notice: words.restricted,
    })
  }

  function toggleExecution() {
    setChange(
      hasExecution
        ? {
            title: isRemote ? words.disableRemoteExecution : words.disableExecution,
            body: words.disableNotice + (isRemote ? words.remoteOnly : words.disableBoth),
            confirmLabel: words.confirmDisable,
            apply: () => bridge.restrict(grant.id, ordinary),
          }
        : {
            title: isRemote ? words.grantRemoteExecution : words.grantExecution,
            body: words.executionNotice(
              phone.phone,
              isRemote ? words.tailscale : words.localGrant,
              grant.botIds.length,
            ),
            confirmLabel: words.confirmExecution,
            isPositive: true,
            apply: () => bridge.grantExecution(grant.id, grant.botIds),
          },
    )
  }

  return (
    <DevicePage title={phone.phone + ' · ' + (isRemote ? words.remoteAccess : words.localAccess)} onBack={onBack}>
      <p className="shrink-0 text-sm leading-[1.55] text-soft">
        {words.grant(shared.length, ordinary.length)}
        {hasExecution && ' · ' + words.executionOn}
      </p>
      <GrantChoices
        first="permissions"
        tab={tab}
        botCount={shared.length}
        permissionCount={ordinary.length}
        onChange={onTab}
      />
      <p className="mb-2.5 shrink-0 text-sm leading-[1.55] text-soft">{description}</p>
      {tab === 'bots' ? (
        <GrantBots
          bots={shared}
          roster={roster}
          checked={new Set(grant.botIds)}
          isDisabled={shared.length <= 1}
          onToggle={isRemote ? removeBot : undefined}
        />
      ) : (
        <>
          <GrantPermissions choices={ordinary} checked={permissions} enabled={ordinary} onToggle={restrict} />
          <Execution
            isRemote={isRemote}
            permissions={permissions}
            localPermissions={phone.permissions ?? []}
            onToggle={toggleExecution}
          />
        </>
      )}
      {isRemote && (
        <div className="mt-3 flex shrink-0 flex-wrap items-center justify-between gap-1.5 [&_button]:flex [&_button]:items-center [&_button]:gap-[5px] [&_button]:px-2.5">
          <Button
            className="mr-auto hover:text-danger"
            onClick={() =>
              setChange({
                title: words.revokingRemote,
                body: words.remoteNotice(phone.phone),
                confirmLabel: words.revokeRemote,
                apply: () => bridge.revoke(grant.id),
                notice: words.remoteRevoked,
              })
            }
          >
            <Icon name="unlink" size={15} />
            {words.revokeRemote}…
          </Button>
          {canGrant && (
            <Button
              onClick={() =>
                setChange({
                  title: words.grantRemoteTitle,
                  body: words.grantNotice(phone.phone, grant.botIds.length, local.length),
                  confirmLabel: words.confirmGrant,
                  isPositive: true,
                  apply: () => bridge.grantRemotePermissions(grant.id, local),
                  notice: words.remoteUpdated,
                })
              }
            >
              {words.grantRemote}…
            </Button>
          )}
          {isOn && (
            <Button disabled={!sharedBots(bots, phone.botIds).length} onClick={onSetup}>
              <Icon name="qr" size={15} />
              {words.remoteReissue}…
            </Button>
          )}
        </div>
      )}
      <AnimatePresence>
        {change && (
          <DeviceConfirm
            title={change.title}
            body={change.body}
            confirmLabel={change.confirmLabel}
            isPositive={change.isPositive}
            onConfirm={() => onCommit(change.apply, change.notice)}
            onClose={() => setChange(null)}
          />
        )}
      </AnimatePresence>
    </DevicePage>
  )
}

interface ExecutionProps {
  permissions: Permissions
  localPermissions: Permissions
  isRemote: boolean
  onToggle: () => void
}

function Execution({ permissions, localPermissions, isRemote, onToggle }: ExecutionProps) {
  const words = strings().devices.mobile
  const hasExecution = permissions.includes('execute')
  const canSend = permissions.includes('send')
  const needsLocal = isRemote && !localPermissions.includes('execute')
  const hint = hasExecution
    ? words.executionActive
    : !canSend
      ? words.executionNeedsSend
      : needsLocal
        ? words.executionNeedsLocal
        : words.executionHint
  return (
    <div className="mt-3 flex shrink-0 flex-wrap items-center gap-2.5 rounded-lg bg-accent/6 px-[11px] py-2.5">
      <div className="min-w-0 flex-1 basis-48">
        <h4 className="text-sm font-semibold">
          {isRemote ? words.remoteExecution : words.execution} · {hasExecution ? words.enabled : words.disabled}
        </h4>
        <small className="block text-xs leading-normal text-soft">{hint}</small>
      </div>
      {canSend && !needsLocal && (
        <Button className="px-2.5 font-medium" onClick={onToggle}>
          {hasExecution ? words.disable : words.enable}
        </Button>
      )}
    </div>
  )
}
