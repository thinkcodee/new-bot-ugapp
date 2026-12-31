import { useEffect, useState } from 'react'
import type { AppBridge } from '../../shared/bridge'
import { strings } from '../../shared/strings'
import { Button } from '../ui/Button'
import { COPIED_LABEL, useCopy } from '../ui/useCopy'
import { SettingsPage, SettingsRow, SettingsSection } from '../settings/SettingsSection'
import { ugnasInfo, ugnasSetWorkspace, type UgnasInfo } from './ugnasBridge'

interface Props {
  bridge: Pick<AppBridge, 'onEvent'>
}

function CopyField({ text }: { text: string }) {
  const [copied, copy] = useCopy()
  return (
    <div className="flex items-center gap-2">
      <code className="rounded-md bg-bubble px-2 py-1 text-sm">{text}</code>
      <Button onClick={() => copy(text)}>{copied ? COPIED_LABEL[copied] : strings().connectors.detail.copy}</Button>
    </div>
  )
}

/** UGOS 专属设置页：Web 浏览器访问（IP/端口、口令开关说明）与工作空间目录挂载状态。 */
export function UgnasWebSettings({ bridge: _bridge }: Props) {
  const words = strings().ugnas.webSettings
  const [info, setInfo] = useState<UgnasInfo | null>(null)
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)
  const [notice, setNotice] = useState('')

  useEffect(() => {
    ugnasInfo().then(setInfo, (cause) => setError(cause instanceof Error ? cause.message : String(cause)))
  }, [])

  const changeWorkspace = async (root: string) => {
    setBusy(true)
    setError('')
    setNotice('')
    try {
      await ugnasSetWorkspace(root)
      setNotice(words.restartHint)
      setInfo(await ugnasInfo())
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : String(cause))
    } finally {
      setBusy(false)
    }
  }

  if (error && !info)
    return (
      <SettingsPage title={words.title}>
        <SettingsSection title={words.title}>
          <p className="text-sm text-danger">{error}</p>
        </SettingsSection>
      </SettingsPage>
    )
  if (!info)
    return (
      <SettingsPage title={words.title}>
        <SettingsSection title={words.title}>
          <p className="text-sm text-soft">{words.loading}</p>
        </SettingsSection>
      </SettingsPage>
    )

  const primary = info.addresses[0] ?? 'NAS_IP'
  const webUrl = info.webPort ? `http://${primary}:${info.webPort}` : ''
  const gatewayUrl = info.gatewayHttpPort ? `http://${primary}:${info.gatewayHttpPort}` : ''
  const isDefaultWorkspace = info.workspaceRoot === info.defaultWorkspaceRoot

  return (
    <SettingsPage title={words.title}>
      <SettingsSection title={words.browserSection}>
        <SettingsRow id="ugnas-web-enabled" label={words.webEnabled} hint={words.webEnabledHint}>
          <span className={info.webEnabled ? 'text-sm text-primary' : 'text-sm text-muted'}>
            {info.webEnabled ? words.enabled : words.disabled}
          </span>
        </SettingsRow>
        {info.webEnabled && info.webPort && (
          <SettingsRow id="ugnas-web-port" label={words.webPort} hint={words.webPortHint}>
            <code className="rounded-md bg-bubble px-2 py-1 text-sm">{info.webPort}</code>
          </SettingsRow>
        )}
        {info.webEnabled && info.webPort && (
          <SettingsRow id="ugnas-web-url" label={words.webUrl} hint={words.webUrlHint}>
            <CopyField text={webUrl} />
          </SettingsRow>
        )}
        {info.webEnabled && info.webPort && (
          <SettingsRow id="ugnas-web-ips" label={words.addresses} hint={words.addressesHint}>
            <div className="flex flex-col gap-1">
              {info.addresses.map((address) => (
                <code key={address} className="rounded-md bg-bubble px-2 py-0.5 text-sm">
                  {address}:{info.webPort}
                </code>
              ))}
              {info.addresses.length === 0 && <span className="text-sm text-muted">{words.noAddress}</span>}
            </div>
          </SettingsRow>
        )}
        <SettingsRow id="ugnas-password" label={words.password} hint={words.passwordHint}>
          <span className="text-sm text-soft">{words.passwordValue}</span>
        </SettingsRow>
        {gatewayUrl && (
          <SettingsRow id="ugnas-gateway-url" label={words.gatewayUrl} hint={words.gatewayUrlHint}>
            <CopyField text={gatewayUrl} />
          </SettingsRow>
        )}
      </SettingsSection>

      <SettingsSection title={words.workspaceSection}>
        <SettingsRow id="ugnas-workspace-current" label={words.workspaceCurrent} hint={words.workspaceCurrentHint}>
          <code className="rounded-md bg-bubble px-2 py-1 text-sm">{info.workspaceRoot}</code>
        </SettingsRow>
        <SettingsRow id="ugnas-shared-entries" label={words.mountedDirs} hint={words.mountedDirsHint}>
          <div className="flex flex-col items-start gap-2">
            {info.sharedEntries.length > 0 ? (
              <div className="flex flex-col gap-1">
                {info.sharedEntries.map((entry) => {
                  const target = `${info.sharedDir}/${entry}`
                  const selected = info.workspaceRoot === target
                  return (
                    <div key={entry} className="flex items-center gap-2">
                      <code className="rounded-md bg-bubble px-2 py-0.5 text-sm">{entry}</code>
                      <Button disabled={busy || selected} onClick={() => changeWorkspace(entry)}>
                        {selected ? words.current : words.use}
                      </Button>
                    </div>
                  )
                })}
              </div>
            ) : (
              <span className="text-sm text-muted">{words.noMounts}</span>
            )}
            {!isDefaultWorkspace && (
              <Button disabled={busy} onClick={() => changeWorkspace('')}>
                {words.resetDefault}
              </Button>
            )}
            {notice && <span className="text-sm text-primary">{notice}</span>}
            {error && <span className="text-sm text-danger">{error}</span>}
          </div>
        </SettingsRow>
        <SettingsRow id="ugnas-shared-dir" label={words.sharedDir} hint={words.sharedDirHint}>
          <code className="rounded-md bg-bubble px-2 py-1 text-sm">{info.sharedDir}</code>
        </SettingsRow>
      </SettingsSection>
    </SettingsPage>
  )
}
