// @vitest-environment node
import fs from 'node:fs'
import path from 'node:path'
import { expect, it } from 'vitest'
import { checkModules, SOURCE_ROOTS } from './scripts/checkModules'
import { unguardedKeys } from './scripts/unguardedKeys'
import { APP_ID, APP_NAME, APP_SLUG } from './shared/appIdentity'

const BUILDER_CONFIG = fs.readFileSync('electron-builder.yml', 'utf8').replaceAll('\r\n', '\n')
const LICENSE_FILES = [
  'LICENSE',
  'TRADEMARKS.md',
  'COMMERCIAL.md',
  'docs/licenseGuide.md',
  'docs/licenseGuide.zh-CN.md',
  'docs/Apache-2.0.txt',
  'THIRD_PARTY_NOTICES.md',
]

it('ships the Apache license and lists the AI SDK packages in the third-party notices', () => {
  const notices = fs.readFileSync('THIRD_PARTY_NOTICES.md', 'utf8')
  const { dependencies } = JSON.parse(fs.readFileSync('package.json', 'utf8'))
  for (const name of Object.keys(dependencies).filter((name) => name === 'ai' || name.startsWith('@ai-sdk/'))) {
    expect(notices).toContain(`\`${name}\``)
  }
  expect(notices).toContain('](docs/Apache-2.0.txt)')
  const license = fs.readFileSync('docs/Apache-2.0.txt', 'utf8')
  expect(license).toContain('Version 2.0, January 2004')
  expect(license).toContain('END OF TERMS AND CONDITIONS')
})

it.each(['', '.zh-CN'])('links the matching license and privacy documents from README%s.md', (suffix) => {
  const readme = fs.readFileSync(`README${suffix}.md`, 'utf8')
  for (const file of [
    'LICENSE',
    'SECURITY.md',
    `PRIVACY${suffix}.md`,
    `docs/licenseGuide${suffix}.md`,
    'COMMERCIAL.md',
    'TRADEMARKS.md',
    'THIRD_PARTY_NOTICES.md',
  ]) {
    expect(readme, `Link ${file} from README${suffix}.md`).toContain(`](${file})`)
    expect(fs.existsSync(file), `Missing license document: ${file}`).toBe(true)
  }
})

it('packs every license document with self-contained links into the installer resources', () => {
  const block = BUILDER_CONFIG.match(/to: licenses\n\s+filter:\n((?:\s+- [^\n]+\n?)+)/)?.[1] ?? ''
  const packed = [...block.matchAll(/^\s+- ([^\s#]+)/gm)].map((match) => match[1])
  expect(packed).toEqual(LICENSE_FILES)
  for (const file of LICENSE_FILES) {
    expect(fs.existsSync(file), `Missing packed license document: ${file}`).toBe(true)
    if (!file.endsWith('.md')) continue
    for (const match of fs.readFileSync(file, 'utf8').matchAll(/\]\(([^)#]+)(?:#[^)]*)?\)/g)) {
      const link = match[1]
      if (/^(?:https?:|mailto:)/.test(link)) continue
      const target = path.posix.normalize(path.posix.join(path.posix.dirname(file), link))
      expect(LICENSE_FILES, `${file} links to ${target}, which is missing from resources/licenses`).toContain(target)
    }
  }
})

it('points both npm manifests at the project license', () => {
  const manifest = JSON.parse(fs.readFileSync('package.json', 'utf8'))
  const lockfile = JSON.parse(fs.readFileSync('package-lock.json', 'utf8'))
  expect(manifest.license).toBe('SEE LICENSE IN LICENSE')
  expect(lockfile.packages[''].license).toBe(manifest.license)
})

function sourceFiles(dir: string): string[] {
  return fs
    .readdirSync(dir, { recursive: true, encoding: 'utf8' })
    .filter((file) => /\.tsx?$/.test(file))
    .map((file) => path.join(dir, file))
}

// AGENTS.md「目录」「文件与函数」: validate imports and exports from the same module graph.
it('keeps module boundaries and exports only names imported by another file', () => {
  const files = [...SOURCE_ROOTS, 'scripts'].flatMap(sourceFiles)
  const sources = new Map(files.map((file) => [file, fs.readFileSync(file, 'utf8')]))
  const { invalidImports, unusedExports } = checkModules(sources)
  expect(invalidImports).toEqual([])
  expect(unusedExports, 'drop the export, or delete it when the file does not use it either').toEqual([])
})

it('keeps usage internals private across imports, re-exports and lazy loading', () => {
  const { invalidImports } = checkModules(
    new Map([
      ['src/settings/SettingsDialog.tsx', `import { UsageSettings } from './usage/UsageSettings'`],
      ['src/settings/usage/UsageSettings.tsx', `import { totalsOf } from './usageStats'`],
      ['src/settings/other.ts', `export { totalsOf } from './usage/usageStats'`],
      ['src/App.tsx', `import('./settings/usage/measure')`],
    ]),
  )
  expect(invalidImports).toHaveLength(2)
  expect(invalidImports[0]).toContain('src/settings/other.ts')
  expect(invalidImports[1]).toContain('src/App.tsx')
})

it('rejects exposing usage internals through its public entry point', () => {
  const { invalidImports } = checkModules(
    new Map([['src/settings/usage/UsageSettings.tsx', "export { totalsOf } from './usageStats'"]]),
  )
  expect(invalidImports).toHaveLength(1)
  expect(invalidImports[0]).toContain('UsageSettings')
})

it('checks side-effect imports and preserves the guide boundary for type imports', () => {
  const { invalidImports } = checkModules(
    new Map([
      ['shared/state.ts', "import '../electron/setup'"],
      ['src/guide/coach.ts', "import type { PanelTab } from '../bot/BotPanel'"],
    ]),
  )
  expect(invalidImports).toHaveLength(2)
  expect(invalidImports[1]).toContain('src/panelTab.ts')
})

it('keeps UI primitives independent of domains while allowing shared types and UI peers', () => {
  const { invalidImports } = checkModules(
    new Map([
      [
        'src/ui/Dialog.tsx',
        `import './Icon'; import type { Theme } from '../preferences'; import '../../shared/strings'`,
      ],
      ['src/ui/Picker.tsx', `import type { Draft } from '../chat/drafts'`],
    ]),
  )
  expect(invalidImports).toHaveLength(1)
  expect(invalidImports[0]).toContain('src/ui/Picker.tsx')
})

it('resolves aliased and type imports to their module, ignoring comments and unrelated namesakes', () => {
  const { unusedExports } = checkModules(
    new Map([
      ['src/one.ts', 'export const count = 1; export type Unit = string'],
      ['src/two.ts', 'export const count = 2'],
      ['src/view.ts', `import { count as total, type Unit } from './one'\n// import { count } from './two'`],
    ]),
  )
  expect(unusedExports).toEqual(['src/two.ts: count'])
})

// docs/conventions.md「样式」: colours, font sizes, radii and shadows come from @theme in src/index.css
it('keeps arbitrary colours, font sizes, radii and shadows out of the components', () => {
  const violations = sourceFiles('src')
    // the avatar and its outfit, the desk on the back of the badge and the makers' marks are illustration; tests hold bot colours as data
    .filter((file) => file.endsWith('.tsx') && !file.endsWith('.test.tsx'))
    .filter(
      (file) =>
        !['BotAvatar.tsx', 'OutfitPiece.tsx', 'ModelLogo.tsx', 'BackupLogo.tsx', 'ConnectorLogo.tsx'].some((name) =>
          file.endsWith(name),
        ),
    )
    .filter((file) => !file.startsWith(path.join('src', 'bot', 'desk', '')))
    .flatMap((file) =>
      [...fs.readFileSync(file, 'utf8').matchAll(/#[0-9a-fA-F]{3,8}\b|\b(?:text|rounded|shadow)-\[[^\]]+\]/g)].map(
        (match) => `${file}: ${match[0]}`,
      ),
    )
  expect(violations).toEqual([])
})

// docs/conventions.md「样式」: the cursor and hover tint of a clickable come from the base layer in src/index.css
it('leaves the clickable feedback to src/index.css', () => {
  const violations = sourceFiles('src')
    .filter((file) => file.endsWith('.tsx') && !file.endsWith('.test.tsx'))
    .flatMap((file) =>
      [
        ...fs
          .readFileSync(file, 'utf8')
          .matchAll(/\bcursor-(?:pointer|default|auto)\b|(?<![\w-])(?:hover|focus|focus-visible):bg-[\w/-]+/g),
      ].map(
        (match) =>
          `${file}: ${match[0]} — drop it; a <button> already gets the cursor and hover tint, disabled or aria-disabled turns them off`,
      ),
    )
  expect(violations).toEqual([])
})

// docs/conventions.md「样式」: a press shrinks the button, so a full-width one flush with its card would open a gap at the card's edges
it('rounds a full-width button so its press shrink reads as a button, not a gap', () => {
  const violations = sourceFiles('src')
    .filter((file) => file.endsWith('.tsx') && !file.endsWith('.test.tsx'))
    .flatMap((file) =>
      [...fs.readFileSync(file, 'utf8').matchAll(/<(?:motion\.)?button\b[^<]*?\bclassName="([^"]*)"/g)]
        .map((match) => match[1])
        .filter((className) => /(?:^|\s)w-full(?:\s|$)/.test(className))
        .filter((className) => !/(?:^|\s)(?:rounded(?:-\w+)?|active:scale-none)(?:\s|$)/.test(className))
        .map(
          (className) =>
            `${file}: ${className} — give it rounded-* and keep it off the card's edges (a p-1.5 wrapper, or mx-*), so the press shrink pulls away from nothing; or active:scale-none when it is the whole of a dialog`,
        ),
    )
  expect(violations).toEqual([])
})

// the press scale makes a button the containing block of its ::after: a stretched one shrinks back to the button, so a click released over the rest of the card is lost
it('keeps a button stretched over its card from shrinking when pressed', () => {
  const violations = sourceFiles('src')
    .filter((file) => file.endsWith('.tsx') && !file.endsWith('.test.tsx'))
    .flatMap((file) =>
      [...fs.readFileSync(file, 'utf8').matchAll(/className="([^"]*\bafter:inset-0\b[^"]*)"/g)]
        .filter((match) => !/\bactive:scale-none\b/.test(match[1]))
        .map(
          (match) =>
            `${file}: ${match[1]} — add active:scale-none to the button, and has-[button:active]:scale-97 to the card for the press`,
        ),
    )
  expect(violations).toEqual([])
})

// docs/conventions.md「样式」: a copy says on the spot whether it copied; useCopy is the one way to the clipboard
it('copies only through useCopy', () => {
  const violations = sourceFiles('src')
    .filter((file) => !/\.test\.tsx?$/.test(file) && !file.endsWith(path.join('ui', 'useCopy.ts')))
    .filter((file) => /navigator\.clipboard|execCommand\(\s*'copy'/.test(fs.readFileSync(file, 'utf8')))
  expect(
    violations,
    'copy with useCopy from src/ui/useCopy.ts, or give a menu item `copy: text`: both say 已复制 where the user clicked',
  ).toEqual([])
})

// a Chinese input method confirms a candidate with Enter and drops it with Escape: acting on them submits half-typed pinyin
it('leaves the Enter and Escape of an input method to the input method', () => {
  const violations = sourceFiles('src')
    .filter((file) => !/\.test\.tsx?$/.test(file))
    .flatMap((file) => unguardedKeys(fs.readFileSync(file, 'utf8'), file).map((line) => `${file}:${line}`))
  expect(violations, 'Return early on isComposing or guard the key comparison on the same event.').toEqual([])
})

it('accepts an earlier composition return for the same event in the same handler', () => {
  expect(
    unguardedKeys(`function pick(event) {
    if (event.nativeEvent.isComposing || !list.current) return
    if (event.key === 'Enter') choose()
  }`),
  ).toEqual([])
})

it('allows either order of a composition guard and an early return with braces', () => {
  const handler = `function pick(event) {
    if (!event.isComposing && event.key === 'Enter') choose()
    if (event.isComposing) { return }
    if (event.key === 'Escape' && open) close()
  }`
  expect(unguardedKeys(handler)).toEqual([])
})

it('does not treat a condition that fires during composition as a guard', () => {
  expect(unguardedKeys("if (event.key === 'Enter' || event.isComposing) choose()")).toEqual([1])
})

it('rejects unrelated, late and commented composition checks', () => {
  expect(
    unguardedKeys(`function pick(event) {
    if (other.isComposing) return
    if (event.key === 'Enter') choose() // isComposing
    if (event.isComposing) return
  }
  function cancel(event) {
    if (event.key === 'Escape') close()
  }`),
  ).toEqual([3, 7])
})

// docs/conventions.md「React」: effects and timers need judgment to get right; they live only in the named hooks of src/ui and in useHarness
it('keeps effects and timers out of components and domain hooks', () => {
  const violations = sourceFiles('src')
    .filter((file) => !/\.test\.tsx?$/.test(file) && !file.startsWith(path.join('src', 'ui', '')))
    .filter((file) => file !== path.join('src', 'useHarness.ts'))
    .filter(
      (file) =>
        file.endsWith('.tsx') ||
        /^use[A-Z]/.test(path.basename(file)) ||
        /\bfrom 'react'/.test(fs.readFileSync(file, 'utf8')),
    )
    .flatMap((file) =>
      [
        ...fs
          .readFileSync(file, 'utf8')
          .matchAll(/\b(?:useEffect|useLayoutEffect|setTimeout|setInterval|requestAnimationFrame)\b/g),
      ].map((match) => `${file}: ${match[0]}`),
    )
  expect(
    violations,
    'derive it while rendering, do it in the event handler, reset state with a key, or sync through a named hook in src/ui',
  ).toEqual([])
})

// AGENTS.md「文件与函数」: a file over the limit holds two concepts and has to be split
const MAX_FILE_LINES = 500

it('keeps every non-test source file within the line limit', () => {
  const violations = SOURCE_ROOTS.flatMap((dir) => sourceFiles(dir))
    .filter((file) => !/\.test\.tsx?$/.test(file))
    .filter((file) => fs.readFileSync(file, 'utf8').trimEnd().split('\n').length > MAX_FILE_LINES)
  expect(violations).toEqual([])
})

// docs/architecture.md「边界与错误」: the sandboxed preload can require only 'electron'; a module it shares with main.ts is split
// into a chunk it cannot load, and the window silently falls back to the demo
it('keeps the preload free of runtime imports other than electron', () => {
  const imports = [
    ...fs.readFileSync('electron/preload.ts', 'utf8').matchAll(/^import (?!type )[^\n]* from '([^']+)'/gm),
  ]
    .map((match) => match[1])
    .filter((source) => source !== 'electron')
  expect(imports, 'inline it in preload.ts or import it with `import type`').toEqual([])
})

// docs/architecture.md「发版」: the version in package.json has its release notes, first in the list
it('has release notes for the version in package.json', async () => {
  const { version } = JSON.parse(fs.readFileSync('package.json', 'utf8'))
  const { RELEASES } = await import('./src/settings/releases')
  expect(RELEASES[0]?.version, `在 src/settings/releases.ts 最前面写上 ${version} 的更新记录`).toBe(version)
})

it('pins the same app version in both package-lock.json entries', () => {
  const { version } = JSON.parse(fs.readFileSync('package.json', 'utf8'))
  const lock = JSON.parse(fs.readFileSync('package-lock.json', 'utf8'))
  expect(lock, `把 package-lock.json 顶层和根包的版本号一起改成 ${version}`).toMatchObject({
    version,
    packages: { '': { version } },
  })
})

// docs/conventions.md「语言」: the interface's words live in shared/strings, one file per language and domain; only text the model alone
// reads (harness/) stays in the code
it('keeps the Chinese of the interface in shared/strings/zh', () => {
  const violations = ['src', 'shared', 'electron']
    .flatMap((dir) => sourceFiles(dir))
    .filter((file) => !/\.test\.tsx?$/.test(file) && !file.startsWith(path.join('shared', 'strings', 'zh', '')))
    // each language is named in itself in the language picker
    .filter((file) => file !== path.join('shared', 'language.ts'))
    .flatMap((file) => {
      const source = fs.readFileSync(file, 'utf8')
      const lines = chineseOutsideComments(source).map((offset) => source.slice(0, offset).split('\n').length)
      return [...new Set(lines)].map((line) => `${file}:${line}`)
    })
  expect(
    violations,
    'add the words to shared/strings/zh/<domain>.ts and shared/strings/en/<domain>.ts, and read them with strings().<domain>.<key>',
  ).toEqual([])
})

const CHINESE = /[\p{Script=Han}　-〿！-～]/u

/** Where `source` has Chinese outside its comments. */
function chineseOutsideComments(source: string): number[] {
  const offsets: number[] = []
  // code up to the } that closes a template's ${, or to the end; returns where it stopped
  const code = (start: number): number => {
    let index = start
    let depth = 0
    while (index < source.length) {
      const char = source[index]
      if (source.startsWith('//', index)) index = endOf(source.indexOf('\n', index))
      else if (source.startsWith('/*', index)) index = endOf(source.indexOf('*/', index)) + 2
      else if (char === "'" || char === '"' || char === '`') index = literal(index)
      else if (char === '}' && depth === 0) return index + 1
      else {
        if (char === '{') depth++
        if (char === '}') depth--
        if (CHINESE.test(char)) offsets.push(index)
        index++
      }
    }
    return index
  }
  // a quote in JSX text (Don't) is not a string: a quoted string ends at the line's end at the latest
  const literal = (start: number): number => {
    const quote = source[start]
    let index = start + 1
    while (index < source.length && source[index] !== quote && (quote === '`' || source[index] !== '\n')) {
      if (source[index] === '\\') index += 2
      else if (quote === '`' && source.startsWith('${', index)) index = code(index + 2)
      else {
        if (CHINESE.test(source[index])) offsets.push(index)
        index++
      }
    }
    return index + 1
  }
  const endOf = (found: number) => (found === -1 ? source.length : found)
  code(0)
  return offsets
}

it('uses the same product name in the browser demo and desktop installers', () => {
  const page = fs.readFileSync('index.html', 'utf8')
  expect(APP_NAME).toBe('NewBot')
  expect(page).toContain(`<title>${APP_NAME}</title>`)
  expect(BUILDER_CONFIG).toContain(`productName: ${APP_NAME}\n`)
  expect(BUILDER_CONFIG).toContain(`shortcutName: ${APP_NAME}\n`)
})

it('keeps the macOS bundle and executable named NewBot as shipped in 1.0.4', () => {
  const mac = BUILDER_CONFIG.match(/^mac:\n((?: +.*\n|\n)+)/m)?.[1]
  expect(BUILDER_CONFIG).not.toMatch(/^executableName *:/m)
  expect(mac, 'Use productName for the .app and its executable.').not.toMatch(/^ +executableName *:/m)
})

it('keeps the installed app ID and package name stable across display name changes', () => {
  const manifest = JSON.parse(fs.readFileSync('package.json', 'utf8'))
  expect(APP_ID).toBe('com.nengyongbot.app')
  expect(APP_SLUG).toBe('new-bot')
  expect(BUILDER_CONFIG).toContain(`appId: ${APP_ID}\n`)
  expect(manifest.name).toBe(APP_SLUG)
  expect(manifest.desktopName).toBe('nengyong-bot.desktop')
})

it('takes the product name in both languages from APP_NAME', () => {
  const hardcoded = sourceFiles('shared/strings').filter((file) => /\bNew ?Bot\b/.test(fs.readFileSync(file, 'utf8')))
  expect(hardcoded, 'Interpolate APP_NAME from shared/appIdentity.ts in product copy.').toEqual([])
})

// docs/architecture.md「启动」: old names are durable contracts, or text about the upgrade itself.
it('keeps the former name at the boundaries that still read it', () => {
  const compatibility = new Set([
    'electron/backupCodec.ts',
    'electron/dataDir.ts',
    'electron/homeLock.ts',
    'electron/prepareHome.ts',
    'electron/previousInstallation.ts',
    'electron/startup.ts',
    'shared/appIdentity.ts',
    'shared/backup.ts',
    'shared/miniAppPage.ts',
    'shared/strings/en/releases.ts',
    'shared/strings/zh/releases.ts',
    'src/settings/WhatsNewLink.tsx',
    'src/ui/persistentStorage.ts',
  ])
  const violations = SOURCE_ROOTS.flatMap(sourceFiles)
    .filter((file) => !/\.test\.tsx?$/.test(file) && !compatibility.has(file.split(path.sep).join('/')))
    .filter((file) => /nengyong/i.test(file) || /nengyong/i.test(fs.readFileSync(file, 'utf8')))
  expect(violations, 'Use APP_NAME for the product and name internal types after their purpose.').toEqual([])
})
