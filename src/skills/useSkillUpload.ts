import { useState } from 'react'
import type { AppBridge } from '../../shared/bridge'
import type { SkillOffer, SkillUploadKind } from '../../shared/skill'
import { strings } from '../../shared/strings'
import { ipcErrorMessage } from '../ipcErrorMessage'

type SkillUploads = Pick<AppBridge, 'uploadSkill' | 'answerSkillUpload'>

export interface SkillUpload {
  offer: SkillOffer | null
  error: string | null
  isPicking: boolean
  pick: (kind: SkillUploadKind) => Promise<void>
  answer: (offer: string, names: string[]) => Promise<void>
  /** UGOS 上待选的技能文件夹路径；其它环境没有这一步。 */
  pendingPath: string | null
  /** 用户在 UGOS 的选择框里定了路径，继续安装。 */
  choose: (path: string) => Promise<void>
  /** 用户关掉了 UGOS 的选择框。 */
  cancel: () => void
}

/**
 * The skills tab's upload from this computer: the card of the skills the last pick found, or why it could not be read.
 * Picking again replaces the card; cancelling the dialog keeps it.
 *
 * On UGOS there is no system file dialog: the authorized folders are listed instead, and the path the user
 * picks is handed to the backend, whose file dialog reads it as if the user had chosen it there.
 */
export function useSkillUpload(botId: string, uploads: SkillUploads): SkillUpload {
  const [offer, setOffer] = useState<SkillOffer | null>(null)
  const [isPicking, setIsPicking] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const [pendingPath, setPendingPath] = useState<string | null>(null)

  const install = async (kind: SkillUploadKind) => {
    setIsPicking(true)
    setError(null)
    try {
      const read = await uploads.uploadSkill(botId, kind)
      if (read) setOffer(read)
    } catch (failure) {
      setError(strings().skills.upload.failed(ipcErrorMessage(failure)))
    } finally {
      setIsPicking(false)
    }
  }

  const pick = async (kind: SkillUploadKind) => {
    setError(null)
    if (import.meta.env.VITE_UGNAS !== 'true') {
      await install(kind)
      return
    }
    // NAS 上没有系统的文件选择框：先列出已授权目录里的技能让用户选
    setIsPicking(true)
    setPendingPath('')
  }

  const choose = async (path: string) => {
    setPendingPath(null)
    if (!path) return
    setIsPicking(true)
    try {
      const { ugnasPickPath } = await import('../ugnas/ugnasBridge')
      await ugnasPickPath(path)
      await install('folder')
    } catch (failure) {
      setError(strings().skills.upload.failed(ipcErrorMessage(failure)))
      setIsPicking(false)
    }
  }

  return {
    offer,
    error,
    isPicking,
    pick,
    answer: (offerId, names) => uploads.answerSkillUpload(botId, offerId, names),
    pendingPath,
    choose,
    cancel: () => {
      setPendingPath(null)
      setIsPicking(false)
    },
  }
}
