import { useState } from 'react'
import { strings } from '../../shared/strings'
import type { SkillUpload } from '../skills/useSkillUpload'
import { Dialog } from '../ui/Dialog'
import { Icon } from '../ui/Icon'
import { IconButton } from '../ui/IconButton'
import { useReadOnMount } from '../ui/useReadOnMount'

interface Props {
  upload: SkillUpload
}

/**
 * UGOS 上的技能选择。
 *
 * NAS 没有系统的文件选择框，所以把已授权目录里带 SKILL.md 的文件夹列出来让用户选，
 * 选中的路径交给后端，后端的文件对话框会把它当作用户在对话框里选的结果。
 */
export function UgnasSkillPicker({ upload }: Props) {
  const words = strings().ugnas.skillPicker
  const [skills, setSkills] = useState<{ name: string; path: string }[] | null>(null)
  const [error, setError] = useState('')

  useReadOnMount(
    async () => {
      const { ugnasSkills } = await import('./ugnasBridge')
      return ugnasSkills()
    },
    setSkills,
    (cause) => setError(cause instanceof Error ? cause.message : String(cause)),
  )

  return (
    <Dialog
      labelledBy="ugnas-skill-picker-title"
      onClose={upload.cancel}
      className="w-[min(520px,92vw)] rounded-2xl bg-canvas p-6"
    >
      <div className="flex items-start justify-between gap-4">
        <div>
          <h2 id="ugnas-skill-picker-title" className="text-lg font-semibold tracking-tight">
            {words.title}
          </h2>
          <p className="mt-1 text-sm text-muted">{words.hint}</p>
        </div>
        <IconButton icon="close" label={words.close} onClick={upload.cancel} />
      </div>

      {error && (
        <p role="alert" className="mt-4 text-sm text-danger">
          {error}
        </p>
      )}
      {!skills && !error && <p className="mt-4 text-sm text-muted">{words.loading}</p>}
      {skills && skills.length === 0 && <p className="mt-4 text-sm text-muted">{words.empty}</p>}

      {skills && skills.length > 0 && (
        <ul className="mt-4 max-h-72 divide-y divide-line overflow-y-auto rounded-xl border border-line">
          {skills.map((skill) => (
            <li key={skill.path}>
              <button
                type="button"
                onClick={() => void upload.choose(skill.path)}
                className="flex w-full items-center gap-3 rounded-md px-4 py-3 text-left"
              >
                <Icon name="skill" size={16} />
                <span className="min-w-0">
                  <span className="block truncate text-sm text-ink">{skill.name}</span>
                  <code className="block truncate text-xs text-muted">{skill.path}</code>
                </span>
              </button>
            </li>
          ))}
        </ul>
      )}
    </Dialog>
  )
}
