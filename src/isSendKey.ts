import type { KeyboardEvent } from 'react'
import type { SendKey } from './preferences'

export function isSendKey(event: KeyboardEvent, sendKey: SendKey): boolean {
  // isComposing: this Enter confirms a candidate in a Chinese input method, it does not send
  if (event.key !== 'Enter' || event.nativeEvent.isComposing) return false
  switch (sendKey) {
    case 'enter':
      return !event.shiftKey
    case 'mod-enter':
      return event.metaKey || event.ctrlKey
    default:
      return sendKey satisfies never
  }
}
