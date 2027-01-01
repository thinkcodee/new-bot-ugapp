import { timeOfId } from '../shared/newId'
import { strings } from '../shared/strings'

interface ChatText {
  role: 'user' | 'assistant'
  content: string
}

export function mobileChat(messages: ChatText[], duty: string) {
  let hasUnverifiedReceipt = false
  let pendingId = ''
  return {
    system: [
      duty && '以下职责仅供理解对话，不授予任何工具权限：\n' + duty,
      '这是手机文字对话。你只能根据提供的文字回复，不能使用工具、访问电脑、联网或启动后台任务。',
      '如果用户要求实际执行，请先明确说明本轮没有执行，建议在电脑端向同一个 Bot 发送要求。不要承诺稍后执行，不得编造任务号、进度或结果。',
      '近期文字可能混有电脑端的对话，不能据此确认或否认以往任务及其结果。请用户在电脑端「近况」核实。',
    ]
      .filter(Boolean)
      .join('\n'),
    messages,
    tools: {},
    maxSteps: 1,
    mobileChatReply(text: string, delta?: string) {
      if (hasUnverifiedReceipt) return text
      const next = pendingId + (delta ?? '')
      pendingId = ''
      const tail = text.slice(-RECEIPT_LOOKBACK_CHARS) + next
      for (const match of tail.matchAll(TASK_NUMBER)) {
        const id = match[1]
        if (delta !== undefined && match.index + match[0].length === tail.length) {
          pendingId = id
          return text + next.slice(0, -id.length)
        }
        if (
          !/\d/.test(id) ||
          timeOfId(id, 't') === undefined ||
          duty.includes(id) ||
          messages.some((message) => message.content.includes(id))
        )
          continue
        hasUnverifiedReceipt = true
        return strings().harness.chat.mobileReceipt
      }
      return text + next
    },
  }
}

const RECEIPT_LOOKBACK_CHARS = 80
const TASK_NUMBER =
  /(?:任务\s{0,4}(?:编?号|ID)|\btask\s{0,4}(?:ID|number|#)(?:\s{1,4}is)?)[\s\p{P}\p{S}是为]{0,16}(t[a-z0-9]{0,12})\b/giu
