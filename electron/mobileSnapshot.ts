import { MAX_MOBILE_THREADS, MobileFrame } from '../shared/mobile'

const MAX_LINE_BYTES = 1048576

export function* mobileSnapshot(snapshot: Extract<MobileFrame, { kind: 'session' | 'bots' }>) {
  if (snapshot.kind === 'bots' || snapshot.protocol < 5) {
    yield 'data: ' + JSON.stringify(MobileFrame.parse(snapshot)) + '\n\n'
    return
  }
  const { groups, ...session } = snapshot
  const total = snapshot.bots.length
  let offset = 0
  do {
    let count = Math.min(MAX_MOBILE_THREADS, total - offset)
    while (true) {
      const frame = MobileFrame.parse({
        ...session,
        ...(offset === 0 && groups && { groups }),
        bots: snapshot.bots.slice(offset, offset + count),
        threads: snapshot.threads.slice(offset, offset + count),
        batch: { offset, total },
      })
      const line = 'data: ' + JSON.stringify(frame) + '\n\n'
      if (Buffer.byteLength(line) <= MAX_LINE_BYTES) {
        yield line
        break
      }
      if (count < 2) throw new Error('Mobile session exceeds the native line limit')
      count = Math.floor(count / 2)
    }
    offset += count
  } while (offset < total)
}
