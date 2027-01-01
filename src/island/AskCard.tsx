import { useIsPresent } from 'motion/react'
import { type ReactNode, useId, useState } from 'react'
import type { Bot } from '../../shared/bot'
import type { Decision } from '../../shared/decisions'
import { strings } from '../../shared/strings'
import { ASK_KINDS, askTitle } from '../askLabels'
import { isSendKey } from '../isSendKey'
import { timeLabel } from '../timeLabel'
import type { AnswerDraft } from '../useDecisions'
import { Icon, type IconName } from '../ui/Icon'

interface Props {
  decision: Decision
  draft: AnswerDraft
  pending: Decision[] // every ask waiting, oldest first: where this one is among them
  bots: Bot[] // whose duty or skills a card is about
  chatBotId: string // whose chat it is in
  onShow: (seq: number) => void // another of the pending
  onAnswer: (answer: string) => void // a question's
  onLook: () => void // a card's, in full
  onIgnore: () => void
  onUndo?: () => void // while the ask ignored just before can be taken back: the head says so
}

/**
 * The island opened on one ask: whose kind and when, what it asks, and its answers in a row; ignoring it is one more
 * choice at the end, quiet. Several waiting: the head pages through them.
 */
export function AskCard(props: Props) {
  const { decision, draft, pending, bots, chatBotId, onShow, onAnswer, onLook, onIgnore, onUndo } = props
  const words = strings().island.asks
  const { ask } = decision
  const isTask = ask.kind === 'question' && Boolean(ask.question.task)
  const titleId = useId()
  const isPresent = useIsPresent()
  return (
    <div inert={!isPresent} className="w-[412px] max-w-[calc(100cqw-6rem)] pt-2.5 pr-3 pb-3.5 pl-4 text-left">
      <div className="flex h-[26px] items-center gap-2 text-sm whitespace-nowrap text-white/60">
        {onUndo ? (
          <>
            <AskDot icon="eyeOff" isQuiet />
            <span className="truncate">{words.ignoredLast}</span>
            <button
              type="button"
              onClick={onUndo}
              className="h-[22px] shrink-0 rounded-full bg-white/14 px-2.5 text-xs font-semibold text-white"
            >
              {words.undo}
            </button>
          </>
        ) : (
          <>
            <AskDot icon={ASK_KINDS[ask.kind].icon} />
            <b className="font-semibold text-white">{ASK_KINDS[ask.kind].label}</b>
            <span>· {timeLabel(decision.at)}</span>
          </>
        )}
        <span className="flex-1" />
        {pending.length > 1 && <Pager decision={decision} pending={pending} onShow={onShow} />}
      </div>
      <p id={titleId} className="mt-1.5 mr-1 text-md leading-normal font-medium">
        {askTitle(ask, bots, chatBotId)}
      </p>
      <Detail decision={decision} />
      <div className="mt-3 flex flex-wrap items-center gap-2">
        {ask.kind === 'question' && !isTask ? (
          ask.question.answers.map((answer, index) => (
            <Choice key={answer} isPrimary={index === 0} onClick={() => onAnswer(answer)}>
              {answer}
            </Choice>
          ))
        ) : (
          <Choice isPrimary onClick={onLook}>
            {isTask ? strings().chat.asks.reviewTask : strings().chat.asks.look}
            <Icon name="chevron" size={14} />
          </Choice>
        )}
        {!isTask && (
          <button
            type="button"
            title={words.ignoreHint}
            onClick={onIgnore}
            className="ml-auto h-[30px] shrink-0 rounded-full px-2.5 text-sm text-white/50"
          >
            {words.ignore}
          </button>
        )}
      </div>
      {ask.kind === 'question' && !isTask && (
        <AnswerInput key={chatBotId} draft={draft} titleId={titleId} onAnswer={onAnswer} />
      )}
    </div>
  )
}

/** The mark of an ask on the island: its kind in a blue dot; grey for one let go. */
export function AskDot({ icon, isQuiet = false }: { icon: IconName; isQuiet?: boolean }) {
  return (
    <span
      data-quiet={isQuiet || undefined}
      className="grid size-[18px] shrink-0 place-items-center rounded-full bg-accent text-white data-quiet:bg-white/20"
    >
      <Icon name={icon} size={12} />
    </span>
  )
}

function Pager({
  decision,
  pending,
  onShow,
}: {
  decision: Decision
  pending: Decision[]
  onShow: (seq: number) => void
}) {
  const words = strings().island.asks
  const at = pending.findIndex(({ seq }) => seq === decision.seq)
  const previous = pending[at - 1]
  const next = pending[at + 1]
  return (
    <span className="flex items-center text-xs tabular-nums">
      <button
        type="button"
        aria-label={words.previous}
        disabled={!previous}
        onClick={() => previous && onShow(previous.seq)}
        className="grid size-[26px] rotate-180 place-items-center rounded-full text-white/80 disabled:opacity-25"
      >
        <Icon name="chevron" size={16} />
      </button>
      {at + 1} / {pending.length}
      <button
        type="button"
        aria-label={words.next}
        disabled={!next}
        onClick={() => next && onShow(next.seq)}
        className="grid size-[26px] place-items-center rounded-full text-white/80 disabled:opacity-25"
      >
        <Icon name="chevron" size={16} />
      </button>
    </span>
  )
}

/** Under a card's title: what it proposes. A question says it all in its title. */
function Detail({ decision }: { decision: Decision }) {
  const { ask } = decision
  const text =
    ask.kind === 'duty'
      ? ask.offer.plan.purpose
      : ask.kind === 'skill'
        ? ask.offer.skills.map((skill) => skill.description).join(' · ')
        : ''
  return text && <p className="mt-0.5 mr-1 line-clamp-2 text-sm leading-normal text-white/60">{text}</p>
}

/** An answer: clicking it says it for the user. The bot's pick, listed first, is white, like the island's other buttons. */
function Choice({ isPrimary, onClick, children }: { isPrimary: boolean; onClick: () => void; children: ReactNode }) {
  return (
    <button
      type="button"
      data-primary={isPrimary || undefined}
      onClick={onClick}
      className="inline-flex min-h-[30px] max-w-full items-center gap-0.5 rounded-2xl bg-white/12 px-3.5 py-1 text-left text-sm wrap-anywhere data-primary:bg-white data-primary:text-black"
    >
      {children}
    </button>
  )
}

function AnswerInput({ draft, titleId, onAnswer }: Pick<Props, 'draft' | 'onAnswer'> & { titleId: string }) {
  const words = strings().island.asks
  const [text, setText] = useState(draft.text)
  const answer = text.trim()
  return (
    <form
      className="mt-3 mr-1 flex items-end gap-2 rounded-2xl bg-white/11 p-1.5 pl-3 text-white/55 ring-1 ring-white/14 ring-inset transition-shadow duration-150 focus-within:ring-white/38"
      onSubmit={(event) => {
        event.preventDefault()
        if (answer) onAnswer(answer)
      }}
    >
      <label className="flex min-w-0 flex-1 items-end gap-2">
        <span className="my-1.5">
          <Icon name="pencil" size={16} />
        </span>
        <textarea
          aria-label={words.answer}
          aria-describedby={titleId}
          placeholder={words.answer}
          rows={1}
          value={text}
          onChange={(event) => {
            setText(event.currentTarget.value)
            draft.onChange(event.currentTarget.value)
          }}
          onKeyDown={(event) => {
            if (!isSendKey(event, draft.sendKey)) return
            event.preventDefault()
            if (!event.repeat) event.currentTarget.form?.requestSubmit()
          }}
          className="my-[3px] field-sizing-content max-h-[110px] min-w-0 flex-1 resize-none overflow-y-auto text-md leading-[22px] text-white outline-none placeholder:text-white/55"
        />
      </label>
      <button
        type="submit"
        disabled={!answer}
        aria-label={words.sendAnswer}
        className="grid size-7 shrink-0 place-items-center rounded-full bg-white text-black disabled:bg-white/12 disabled:text-white/42"
      >
        <Icon name="arrowUp" size={18} />
      </button>
    </form>
  )
}
