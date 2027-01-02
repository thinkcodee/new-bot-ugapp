import { useState } from 'react'
import type { AppBridge } from '../../shared/bridge'
import { strings } from '../../shared/strings'
import { Button } from '../ui/Button'
import { Switch } from '../ui/Switch'
import { TextInput } from '../ui/TextInput'
import { COPIED_LABEL, useCopy } from '../ui/useCopy'
import { useReadOnMount } from '../ui/useReadOnMount'
import { SettingsPage, SettingsRow, SettingsSection } from '../settings/SettingsSection'
import { ugnasInfo, ugnasSetWeb, ugnasSetWorkspace, type UgnasInfo } from './ugnasBridge'

interface Props {
  bridge: Pick<AppBridge, 'onEvent'>
}

function CopyField({ text }: { text: string }) {
  const [copied, copy] = useCopy()
  return (
    <div className="flex min-w-0 items-center gap-2">
      <code className="min-w-0 rounded-md bg-bubble px-2 py-1 text-sm break-all">{text}</code>
      <Button onClick={() => copy(text)}>{copied ? COPIED_LABEL[copied] : strings().connectors.detail.copy}</Button>
    </div>
  )
}

/**
 * UGOS 专属设置页。
 *
 * 「Web 浏览器访问」默认关闭：只有在这里打开开关，应用才会监听浏览器直连端口；
 * 端口可留空（用系统分配的端口）或自定义，改动立即生效，无需重启。
 */
export function UgnasWebSettings({ bridge: _bridge }: Props) {
  const words = strings().ugnas.webSettings
  const [info, setInfo] = useState<UgnasInfo | null>(null)
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)
  const [notice, setNotice] = useState('')
  const [portInput, setPortInput] = useState('')
  const [manualPath, setManualPath] = useState('')

  useReadOnMount(
    () => ugnasInfo(),
    (data) => {
      setInfo(data)
      setPortInput(data.webPort ? String(data.webPort) : '')
    },
    (cause) => setError(cause instanceof Error ? cause.message : String(cause)),
  )

  const refresh = async () => setInfo(await ugnasInfo())

  const applyWeb = async (enabled: boolean, port?: number) => {
    setBusy(true)
    setError('')
    setNotice('')
    try {
      await ugnasSetWeb(enabled, port)
      await refresh()
      setNotice(enabled ? words.enabledNotice : words.disabledNotice)
    } catch (cause) {
      const reason = cause instanceof Error ? cause.message : String(cause)
      setError(reason === 'port_in_use' ? words.portInUse : reason === 'no_port_available' ? words.noPort : reason)
      await refresh()
    } finally {
      setBusy(false)
    }
  }

  const changeWorkspace = async (root: string) => {
    setBusy(true)
    setError('')
    setNotice('')
    try {
      await ugnasSetWorkspace(root)
      setNotice(words.restartHint)
      await refresh()
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : String(cause))
    } finally {
      setBusy(false)
    }
  }

  if (!info)
    return (
      <SettingsPage title={words.title}>
        <SettingsSection title={words.title}>
          <p className="text-sm text-soft">{error || words.loading}</p>
        </SettingsSection>
      </SettingsPage>
    )

  const primary = info.addresses[0] ?? 'NAS_IP'
  const webUrl = info.webEnabled && info.webPort ? `http://${primary}:${info.webPort}` : ''
  const gatewayUrl = info.gatewayHttpPort ? `http://${primary}:${info.gatewayHttpPort}` : ''
  const isDefaultWorkspace = info.workspaceRoot === info.defaultWorkspaceRoot
  const portValue = Number(portInput)
  const portValid = portInput.trim() === '' || (Number.isInteger(portValue) && portValue >= 1 && portValue <= 65535)

  return (
    <SettingsPage title={words.title}>
      <SettingsSection title={words.browserSection}>
        <SettingsRow id="ugnas-web-enabled" label={words.webEnabled} hint={words.webEnabledHint}>
          <Switch
            id="ugnas-web-enabled"
            label={words.webEnabled}
            isOn={info.webEnabled}
            onChange={(isOn) => applyWeb(isOn, portValid && portValue ? portValue : undefined)}
          />
        </SettingsRow>
        <SettingsRow id="ugnas-web-port" label={words.webPort} hint={words.webPortHint}>
          <div className="flex items-center gap-2">
            <TextInput
              id="ugnas-web-port"
              value={portInput}
              inputMode="numeric"
              placeholder={words.autoPort}
              onChange={(event) => setPortInput(event.target.value)}
              className="h-9 w-28 rounded-md font-mono"
            />
            <Button
              disabled={busy || !portValid || !info.webEnabled}
              onClick={() => applyWeb(true, portValid && portValue ? portValue : 0)}
            >
              {words.applyPort}
            </Button>
          </div>
        </SettingsRow>
        {webUrl && (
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
        <SettingsRow
          id="ugnas-password"
          label={words.password}
          hint={
            <>
              <p>{words.passwordHint}</p>
              <p className="mt-1">{words.passwordValue}</p>
            </>
          }
        />
        {gatewayUrl && (
          <SettingsRow id="ugnas-gateway-url" label={words.gatewayUrl} hint={words.gatewayUrlHint}>
            <CopyField text={gatewayUrl} />
          </SettingsRow>
        )}
        {notice && <p className="px-5 pb-3 text-sm text-primary">{notice}</p>}
        {error && <p className="px-5 pb-3 text-sm text-danger">{error}</p>}
      </SettingsSection>

      <SettingsSection title={words.workspaceSection}>
        <SettingsRow
          id="ugnas-workspace-current"
          label={words.workspaceCurrent}
          hint={
            <>
              <p>{words.workspaceCurrentHint}</p>
              <code className="mt-1 block font-mono break-all">{info.workspaceRoot}</code>
            </>
          }
        />
        <SettingsRow id="ugnas-shared-entries" label={words.mountedDirs} hint={words.mountedDirsHint}>
          <div className="flex flex-col items-end gap-2">
            {info.sharedEntries.length > 0 ? (
              <div className="flex max-w-full flex-col items-end gap-2">
                {info.sharedEntries.map((entry) => {
                  const selected = info.workspaceRoot === entry.path
                  return (
                    <div key={entry.relative} className="flex max-w-full items-center gap-2">
                      <div className="flex min-w-0 flex-col items-end">
                        <span className="text-sm text-ink">{entry.name}</span>
                        <code className="text-xs text-muted break-all">{entry.path}</code>
                      </div>
                      <Button disabled={busy || selected} onClick={() => changeWorkspace(entry.relative)}>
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
          </div>
        </SettingsRow>
        <SettingsRow id="ugnas-workspace-manual" label={words.manualPath}>
          <div className="flex items-center gap-2">
            <TextInput
              id="ugnas-workspace-manual"
              value={manualPath}
              placeholder={words.manualPlaceholder}
              onChange={(event) => setManualPath(event.target.value)}
              className="h-9 w-72 rounded-md font-mono"
            />
            <Button disabled={busy || manualPath.trim() === ''} onClick={() => changeWorkspace(manualPath.trim())}>
              {words.applyManual}
            </Button>
          </div>
        </SettingsRow>
        <p className="px-5 py-2 text-xs text-muted">{words.manualPathHint}</p>
        <SettingsRow
          id="ugnas-shared-dir"
          label={words.sharedDir}
          hint={
            <>
              <p>{words.sharedDirHint}</p>
              <code className="mt-1 block font-mono break-all">{info.sharedDir}</code>
            </>
          }
        />
      </SettingsSection>
    </SettingsPage>
  )
}
