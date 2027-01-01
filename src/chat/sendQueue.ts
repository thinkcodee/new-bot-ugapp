import type { AttachmentFile } from '../../shared/attachment'

interface PendingSend {
  botId: string
  files: File[]
  quoteSeq: number | null
  onReady: (attachments: AttachmentFile[], quoteSeq: number | null) => void
  onFailure: (error: unknown) => void
}

export function createSendQueue() {
  const preparing = new Map<string, Promise<void>>()
  const pendingQuotes = new Set<{ botId: string; seq: number }>()

  return {
    dropQuotes(botId: string, seqs: number[]) {
      for (const quote of pendingQuotes) {
        if (quote.botId === botId && seqs.includes(quote.seq)) pendingQuotes.delete(quote)
      }
    },
    prepare({ botId, files, quoteSeq, onReady, onFailure }: PendingSend) {
      const quote = quoteSeq === null ? null : { botId, seq: quoteSeq }
      if (quote) pendingQuotes.add(quote)

      const ready = (preparing.get(botId) ?? Promise.resolve())
        .then(async () => {
          const attachments = await Promise.all(
            files.map(async (file) => ({ name: file.name, data: new Uint8Array(await file.arrayBuffer()) })),
          )
          onReady(attachments, quote && pendingQuotes.has(quote) ? quote.seq : null)
        })
        .catch(onFailure)
      preparing.set(botId, ready)
      ready.then(() => {
        if (quote) pendingQuotes.delete(quote)
        if (preparing.get(botId) === ready) preparing.delete(botId)
      })
    },
  }
}
