import { type ESTree, parseSync, Visitor } from 'vite'

export function unguardedKeys(source: string, file = 'input.tsx') {
  if (!/Enter|Escape/.test(source)) return []
  const guarded = new Set<number>()
  const lines: number[] = []
  const { program } = parseSync(file, source, { preserveParens: false })
  new Visitor({
    BlockStatement({ body }) {
      const returned = new Set<string>()
      for (const statement of body) {
        if (statement.type !== 'IfStatement') continue
        const { test, consequent } = statement
        for (const part of terms(test, '&&')) {
          const event = keyEvent(part)
          if (event && returned.has(event)) guarded.add(part.start)
        }
        const first = consequent.type === 'BlockStatement' ? consequent.body[0] : consequent
        if (first?.type !== 'ReturnStatement') continue
        for (const part of terms(test, '||')) {
          const event = composingEvent(part)
          if (event) returned.add(event)
        }
      }
    },
    LogicalExpression(expression) {
      const { operator } = expression
      if (operator === '??') return
      const comparison = operator === '&&' ? '===' : '!=='
      const parts = terms(expression, operator)
      for (const part of parts) {
        if (part.type !== 'BinaryExpression' || part.operator !== comparison) continue
        const event = keyEvent(part)
        if (event && parts.some((term) => composingEvent(term, operator === '&&') === event)) guarded.add(part.start)
      }
    },
    BinaryExpression(node) {
      if (keyEvent(node) && !guarded.has(node.start)) lines.push(source.slice(0, node.start).split('\n').length)
    },
  }).visit(program)
  return lines
}

function terms(node: ESTree.Expression, operator: '&&' | '||'): ESTree.Expression[] {
  if (node.type !== 'LogicalExpression' || node.operator !== operator) return [node]
  return [...terms(node.left, operator), ...terms(node.right, operator)]
}

function keyEvent(node: ESTree.Node) {
  if (node.type !== 'BinaryExpression' || (node.operator !== '===' && node.operator !== '!==')) return
  const { left, right } = node
  if (right.type !== 'Literal' || (right.value !== 'Enter' && right.value !== 'Escape')) return
  if (left.type === 'Identifier' && left.name === 'key') return 'key'
  const event = receiver(left, 'key')
  if (event?.type === 'Identifier') return event.name
}

function composingEvent(term: ESTree.Expression, expectNegation = false) {
  const isNegated = term.type === 'UnaryExpression' && term.operator === '!'
  if (isNegated !== expectNegation) return
  const object = receiver(isNegated ? term.argument : term, 'isComposing')
  if (!object) return
  const event = receiver(object, 'nativeEvent') ?? object
  if (event.type === 'Identifier') return event.name
}

function receiver(node: ESTree.Node, property: string) {
  if (node.type === 'MemberExpression' && !node.computed && node.property.name === property) return node.object
}
