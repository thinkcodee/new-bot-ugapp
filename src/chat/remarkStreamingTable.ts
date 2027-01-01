import type { Root, TableRow } from 'mdast'
import type { Processor } from 'unified'
import type { Node } from 'unist'

interface TablePrefix {
  text: string
  start: number
  body: number
  rows: TableRow[]
}

export function remarkStreamingTable() {
  let saved: TablePrefix | undefined
  return function (this: Processor) {
    const parse = this.parser
    if (!parse) return
    this.parser = (text, file) => {
      // Reference definitions can change the meaning of cells that have already arrived.
      if (text.includes(']:') || text.includes('\r')) {
        saved = undefined
        return parse(text, file)
      }
      const prior =
        saved && text.startsWith(saved.text) && (!text[saved.text.length] || '|\n'.includes(text[saved.text.length]))
          ? saved
          : undefined
      const skipped = prior ? prior.text.length - prior.body : 0
      const source = prior ? text.slice(0, prior.body) + text.slice(prior.text.length) : text
      const tree = parse(source, file)
      if (!isMarkdown(tree)) return prior ? parse(text, file) : tree
      const table = tree.children.find((child) => child.type === 'table')
      const start = table?.position?.start.offset
      if (!table || start === undefined || (prior && prior.start !== start)) {
        saved = undefined
        return prior ? parse(text, file) : tree
      }
      const [header, ...next] = table.children
      const body = prior?.body ?? next[0]?.position?.start.offset
      if (body === undefined || (!prior && (source[body] !== '|' || source[body - 1] !== '\n'))) {
        saved = undefined
        return tree
      }
      if (prior) file.data.parsedSource = source
      const rows = prior ? [...prior.rows, ...next] : next
      const last = next.at(-1)?.position?.end.offset
      const complete = last !== undefined && source[last] === '\n' ? next : next.slice(0, -1)
      const end = complete.at(-1)?.position?.end.offset
      saved =
        end === undefined
          ? prior
          : { text: text.slice(0, end + skipped + 1), start, body, rows: [...(prior?.rows ?? []), ...complete] }
      const finished = saved && saved.rows.length === rows.length && text[saved.text.length] === '\n'
      const tableSource = finished && saved ? saved.text.slice(start) : undefined
      if (tableSource && !tableSource.includes('[')) {
        table.children = [header]
        table.data = { hProperties: { tableSource } }
      } else if (prior) {
        table.children = [header, ...rows]
      }
      return tree
    }
  }
}

function isMarkdown(node: Node): node is Root {
  return node.type === 'root' && 'children' in node
}
