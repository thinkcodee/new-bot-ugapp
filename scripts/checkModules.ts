import { posix as path } from 'node:path'
import { parseSync, Visitor } from 'vite'

// AGENTS.md「目录」: shared ← harness ← electron, shared ← src.
const ALLOWED_IMPORTS: Record<string, string[]> = {
  shared: [],
  harness: ['shared'],
  electron: ['harness', 'shared'],
  src: ['shared'],
}
export const SOURCE_ROOTS = Object.keys(ALLOWED_IMPORTS)
const USAGE_ENTRY = 'src/settings/usage/UsageSettings'

export function checkModules(sources: ReadonlyMap<string, string>) {
  const invalidImports: string[] = []
  const exports = new Map<string, Set<string>>()
  const imports = new Map<string, Set<string>>()

  for (const [filename, source] of sources) {
    const file = filename.replaceAll('\\', '/')
    const parsed = parseSync(file, source)
    if (parsed.errors.length) throw new Error(`${file}: ${parsed.errors[0].message}`)
    const { staticImports, staticExports, dynamicImports } = parsed.module
    const names = new Set<string>()
    const id = moduleId(file)

    function recordImport(request: string, imported: (string | null)[]) {
      if (!request.startsWith('.')) return
      const target = moduleId(path.join(path.dirname(file), request))
      const hint = importError(file, target)
      if (hint) invalidImports.push(`${file} imports ${target}: ${hint}`)
      if (id === target) return
      const used = imports.get(target) ?? new Set<string>()
      for (const name of imported) used.add(name ?? '*')
      imports.set(target, used)
    }

    for (const { moduleRequest, entries } of staticImports)
      recordImport(
        moduleRequest.value,
        entries.map(({ importName }) => importName.name),
      )
    for (const { entries } of staticExports) {
      for (const { moduleRequest, importName, exportName } of entries) {
        if (moduleRequest) recordImport(moduleRequest.value, [importName.name])
        if (id === USAGE_ENTRY && exportName.name !== 'UsageSettings')
          invalidImports.push(`${file}: Only export UsageSettings. Keep ${exportName.name ?? '*'} inside usage/.`)
        if (exportName.name) names.add(exportName.name)
      }
    }
    if (dynamicImports.length || /\bimport\s*\(/.test(source)) {
      new Visitor({
        ImportExpression({ source }) {
          if (source.type === 'Literal' && typeof source.value === 'string') recordImport(source.value, ['*'])
          if (source.type === 'TemplateLiteral' && !source.expressions.length)
            recordImport(source.quasis[0].value.raw, ['*'])
        },
        TSImportType({ source, qualifier }) {
          recordImport(source.value, [qualifier?.type === 'Identifier' ? qualifier.name : '*'])
        },
      }).visit(parsed.program)
    }
    if (SOURCE_ROOTS.includes(file.split('/')[0]) && !/\.test\.tsx?$/.test(file)) exports.set(file, names)
  }

  const unusedExports: string[] = []
  for (const [file, names] of exports) {
    const used = imports.get(moduleId(file))
    // Namespace imports and lazy loads can pass the whole module to a consumer.
    if (used?.has('*')) continue
    for (const name of names) if (!used?.has(name)) unusedExports.push(`${file}: ${name}`)
  }
  return { invalidImports, unusedExports }
}

function moduleId(file: string) {
  return file.replace(/\.[jt]sx?$/, '')
}

function importError(file: string, target: string) {
  const [root] = file.split('/')
  const [destination, folder, child] = target.split('/')
  if (SOURCE_ROOTS.includes(root) && destination !== root && !ALLOWED_IMPORTS[root].includes(destination))
    return `Keep imports within ${[root, ...ALLOWED_IMPORTS[root]].join(' or ')}.`
  if (file.startsWith('src/ui/') && destination === 'src' && child && folder !== 'ui')
    return 'Pass domain data through props or move the component into its domain.'
  if (target.startsWith('src/settings/usage/') && !file.startsWith('src/settings/usage/') && target !== USAGE_ENTRY)
    return 'Import UsageSettings from src/settings/usage/UsageSettings and keep its details inside usage/.'
  if ((file.startsWith('src/guide/') || file === 'src/bot/usePanelNav.ts') && target === 'src/bot/BotPanel')
    return 'Import the panel tabs and their type from src/panelTab.ts.'
}
