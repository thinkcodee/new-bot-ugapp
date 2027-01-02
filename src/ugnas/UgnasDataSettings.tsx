import { useState } from 'react'
import { strings } from '../../shared/strings'
import { SettingsPage, SettingsRow, SettingsSection } from '../settings/SettingsSection'
import { Button } from '../ui/Button'
import { COPIED_LABEL, useCopy } from '../ui/useCopy'
import { useReadOnMount } from '../ui/useReadOnMount'
import { ugnasInfo, type UgnasInfo } from './ugnasBridge'

interface Props {
  onOpenWorkspace: () => void
}

/**
 * UGOS 专属的「数据」设置页。
 *
 * 桌面版的数据目录迁移与自动备份依赖 Electron 的原生文件对话框，在 NAS 上不可用；
 * 数据目录由 UGOS 应用中心分配并管理。这里只做只读展示，并把真正可配置的
 * 「工作空间目录」引导到 NAS 与浏览器访问设置页，避免显示 404 报错和无效按钮。
 */
export function UgnasDataSettings({ onOpenWorkspace }: Props) {
  const words = strings().ugnas.dataSettings
  const [info, setInfo] = useState<UgnasInfo | null>(null)
  const [error, setError] = useState('')
  const [copied, copy] = useCopy()

  useReadOnMount(
    () => ugnasInfo(),
    setInfo,
    (cause) => setError(cause instanceof Error ? cause.message : String(cause)),
  )

  return (
    <SettingsPage title={words.title} intro={words.intro}>
      <SettingsSection title={words.location}>
        <SettingsRow
          id="ugnas-data-dir"
          label={words.dataDir}
          hint={
            <>
              <p>{words.dataDirHint}</p>
              <code className="mt-1 block font-mono break-all">{info?.dataDir ?? words.loading}</code>
            </>
          }
        >
          <Button disabled={!info} onClick={() => info && copy(info.dataDir)}>
            {copied ? COPIED_LABEL[copied] : strings().connectors.detail.copy}
          </Button>
        </SettingsRow>
        <SettingsRow
          id="ugnas-workspace-root"
          label={words.workspace}
          hint={
            <>
              <p>{words.workspaceHint}</p>
              <code className="mt-1 block font-mono break-all">{info?.workspaceRoot ?? words.loading}</code>
            </>
          }
        />
        <SettingsRow id="ugnas-workspace-action" label={words.workspaceAction} hint={words.workspaceActionHint}>
          <Button onClick={onOpenWorkspace}>{words.openWorkspace}</Button>
        </SettingsRow>
      </SettingsSection>

      <SettingsSection title={words.backupSection}>
        <SettingsRow
          label={words.backupTitle}
          hint={
            <>
              <p>{words.backupHint}</p>
              <p className="mt-1">{words.backupManagedByNas}</p>
            </>
          }
        />
      </SettingsSection>
      {error && (
        <p role="alert" className="mt-4 px-1 text-sm text-danger">
          {error}
        </p>
      )}
    </SettingsPage>
  )
}
