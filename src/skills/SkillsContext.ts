import { createContext, useContext } from 'react'
import type { AppBridge } from '../../shared/bridge'
import type { SkillReader } from './SkillFiles'
import type { SkillUpload } from './useSkillUpload'

/** What the skills in the chat and the panel need of the bridge. */
interface Skills {
  reader: SkillReader
  manager: Pick<AppBridge, 'answerSkillOffer' | 'removeSkills'>
  upload: SkillUpload
}

export const SkillsContext = createContext<Skills | null>(null)

export function useSkills(): Skills {
  const value = useContext(SkillsContext)
  if (!value) throw new Error('useSkills needs a <SkillsContext> above it')
  return value
}
