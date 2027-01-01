import { expect, it, vi } from 'vitest'
import { createSendQueue } from './sendQueue'

it('drops a deleted quote only in its own chat even when another chat has the same sequence number', async () => {
  const queue = createSendQueue()
  const chief = vi.fn()
  const secretary = vi.fn()
  const message = { files: [], quoteSeq: 1, onFailure: vi.fn() }
  queue.prepare({ ...message, botId: 'chief', onReady: chief })
  queue.prepare({ ...message, botId: 'secretary', onReady: secretary })
  queue.dropQuotes('chief', [1])

  await vi.waitFor(() => {
    expect(chief).toHaveBeenCalledExactlyOnceWith([], null)
    expect(secretary).toHaveBeenCalledExactlyOnceWith([], 1)
  })
})
