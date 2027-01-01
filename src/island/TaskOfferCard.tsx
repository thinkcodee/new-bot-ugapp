import { useRef, useState } from 'react'
import type { Bot } from '../../shared/bot'
import type { TaskOffer } from '../../shared/decisions'
import { strings } from '../../shared/strings'
import { ipcErrorMessage } from '../ipcErrorMessage'
import { useTasks } from '../TasksContext'
import { Button, PrimaryButton } from '../ui/Button'

interface Props {
  task: TaskOffer
  botId: string
  bots: Bot[]
  seq: number
}

export function TaskOfferCard({ task, botId, bots, seq }: Props) {
  const { answerTaskOffer } = useTasks()
  const submitted = useRef(false)
  const [isSaving, setSaving] = useState(false)
  const [error, setError] = useState('')
  const words = strings().chat.asks
  const actions = strings().harness.tasks
  const executor = bots.find((item) => item.id === task.botId)
  const checks = evidenceLines(task)

  async function answer(isAccepted: boolean) {
    if (!answerTaskOffer || submitted.current) return
    submitted.current = true
    setSaving(true)
    setError('')
    try {
      await answerTaskOffer(botId, seq, task.offer, isAccepted)
    } catch (failure) {
      submitted.current = false
      setError(ipcErrorMessage(failure))
      setSaving(false)
    }
  }

  return (
    <>
      <div className="min-h-0 space-y-3 overflow-y-auto p-4 text-sm wrap-anywhere">
        <div>
          <h3 className="text-md font-semibold">{task.title}</h3>
          <p className="text-muted">{words.executor(executor?.name ?? task.botId)}</p>
          {task.flowId && <p className="text-muted">{words.flow(task.flowId)}</p>}
        </div>
        <div>
          <h4 className="mb-1 font-medium">{words.taskScope}</h4>
          <p className="rounded-lg bg-canvas p-3 leading-relaxed whitespace-pre-wrap">{task.brief}</p>
        </div>
        {checks.length > 0 && (
          <div>
            <h4 className="mb-1 font-medium">{words.taskEvidence}</h4>
            <ul className="space-y-1 font-mono text-xs text-soft">
              {checks.map((line) => (
                <li key={line}>{line}</li>
              ))}
            </ul>
          </div>
        )}
      </div>
      <div className="shrink-0 border-t border-line p-4">
        <p className="mb-3 text-sm text-muted">{words.taskConsent}</p>
        {error && (
          <p role="alert" className="mb-3 text-sm text-danger">
            {error}
          </p>
        )}
        <div className="flex justify-end gap-2">
          <Button disabled={isSaving || !answerTaskOffer} onClick={() => answer(false)}>
            {actions.decline}
          </Button>
          <PrimaryButton disabled={isSaving || !answerTaskOffer || !executor} onClick={() => answer(true)}>
            {actions.approve}
          </PrimaryButton>
        </div>
      </div>
    </>
  )
}

function evidenceLines({ evidence }: TaskOffer) {
  const github = evidence?.github
  const lines = new Set([...(evidence?.files ?? []), ...(evidence?.tools ?? [])])
  if (github) {
    const { repository, pullNumber, headSha, workflow, branch, tag } = github
    lines.add([repository, pullNumber && '#' + pullNumber, headSha].filter(Boolean).join(' · '))
    if (workflow || branch) lines.add([workflow, branch].filter(Boolean).join(' · '))
    if (tag) lines.add(tag)
  }
  return [...lines]
}
