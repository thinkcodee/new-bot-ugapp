# 专项代码规范

按[项目入口](../AGENTS.md)中的任务索引查对应小节。涉及数据解析、安全或错误处理时另见[边界与错误](architecture.md#边界与错误)。

## 规则放在哪

这份文档是最后一道防线。Agent 会忘了读文字，但绕不过编译器和测试。

- **每纠正 Agent 一次，先把纠正变成检查，而不是往这里加一行字。** 选能做到的最靠前一层：
  1. 架构与 API：让错的写法写不出来，比如删掉那个选项，或者换一个不会用错的接口。
  2. 类型：让错的写法编译不过。
  3. 检查：加一条 Biome 规则，或在 `conventions.test.ts` 里加一个 `it`。
  4. 文字：只有需要判断的，才写进这里。
- **需要判断才能用对的东西，直接禁掉**，不靠 review 一个个看。
- **报错要说清怎么改。** 只说"不许"，Agent 会去找替身绕过去。
- **加检查的那次改动，同时清掉存量。** Agent 会照抄仓库里已有的写法，留一处旧写法，很快就会长出十处。
- 下文标了「Biome 会拦」「`conventions.test.ts` 会拦」的已经由机器执行；没标的靠自觉，也是下一批该变成检查的。

## 命名

- **用完整的词。** 单字母只用于单行回调的参数。

  ```ts
  // Bad
  const C = Object.fromEntries(PALETTE.map((p) => [p.id, p.value]))
  <SidebarList h={list} />

  // Good
  const colorById = Object.fromEntries(PALETTE.map((p) => [p.id, p.value]))
  ```

## TypeScript

- 对象形状用 `interface`，联合与别名用 `type`。
- **不写 `as` 和 `!`**（`as const`、`satisfies` 除外）。收窄，或者在边界解析。`!` 和不安全的 `as` Biome 会拦。

  ```ts
  // Bad
  const item = items[i] as Item

  // Good
  const item = items[i]
  if (item === 'separator') return
  ```

- **遍历联合用 `switch`，让编译器查漏。** 不写 `else if` 长链。

  ```ts
  switch (event.kind) {
    case 'draft':
      return { ...state, draft: event.text }
    case 'busy':
      return { ...state, busy: event.busy }
    default:
      return event satisfies never
  }
  ```

- `const` 优先，提前返回，不写 `else`。
- **数据不可变。** 不改入参，不改 state。状态更新写成纯函数 `(state, 参数) => state`。必须可变的地方（store 的闭包、ref）要小、集中、有名字。
- 不用 class（`Error` 子类除外）、enum、namespace。模块加工厂函数（`createStore`）就够。

## 语言

- **界面上的字只住在 `shared/strings/`。** `zh/` 和 `en/` 下按领域各一个文件（`settings.ts`、`miniApp.ts`……），代码里写 `strings().<领域>.<键>`。带参数的写成函数：`` closeApp: (name: string) => `关闭 ${name}` ``。英文文件的类型是 `Strings['<领域>']`，少了键、参数对不上都编译不过。`src/`、`shared/`、`electron/` 里 `shared/strings/zh/` 以外出现中文，`conventions.test.ts` 会拦。
- **人看得到的都算**：界面、报错、通知、菜单、原生对话框、引导、更新记录、演示数据、落盘后给人看的默认值。
- **只给模型读的字留在 `harness/` 的代码里，写中文**：系统提示词、工具说明、只回给模型的工具结果。模型用什么语言回复，由提示词里跟着应用语言的那一行决定。
- **键按用途起名，不按字面**：`closeApp`，不是 `closeName`。一个领域里按界面分组，最多再嵌一层。
- **`src/` 之外，`strings()` 只在函数里调用。** 主进程加载完模块才知道语言，运行中还会换。对象表里的字段用 getter（`TIERS` 的 `name`），zod 的报错写成 `{ error: () => strings()… }`。`src/` 的模块可以在顶层调用：`main.tsx` 先定好语言再加载应用，换语言时窗口重新加载。
- 日期和数字按 `locale()`（`shared/language.ts`）格式化，不写死 `'zh-CN'`；英文的单复数在英文文件里用 `plural`。
- 英文沿用 README 的叫法：bot、main bot、task、routine、flow、mini app、library、panel、island、badge、desk。界面里用句首大写（Open data folder），只有 macOS 原生菜单用标题大写。

## React

- **一个组件一件事。** `App` 只组装，不存业务状态，不写定时器。
- **能算出来的不存。** state 放在用它的最低一层。
- **不传"回调包"。** 一个 prop 里塞了一堆回调，说明状态放错了层；跨三层以上再用 context。
- **hook 返回数据和函数，不返回 JSX。**
- 几份 `Record<id, …>` 被同一串事件更新时，合成一个 reducer：`(state, event) => state`。
- **组件和领域 hook 里不写 `useEffect`、`useLayoutEffect`，也不用 `setTimeout`、`requestAnimationFrame` 等渲染或排先后。** 它们需要判断才能用对，Agent 最常用错。`conventions.test.ts` 会拦。按情况换成：
  - 能从 props、state 算出来的：渲染时直接算。
  - 用户操作引起的：写在事件处理函数里。
  - prop 变了要重置状态：给组件换 `key`。
  - 和外部系统同步（bridge 订阅、DOM 事件、焦点、定时器）：用 `src/ui/` 里起好名字的 hook；没有合适的，就在 `ui/` 新加一个，名字说清它同步的是什么。
- effect 只住在 `src/ui/` 的 hook 和 `src/useHarness.ts` 里。在那里要读最新的 props，用 `useEffectEvent`，不手写 `ref.current = value`。

## 样式

- **颜色、字号、圆角、阴影、缓动、时长只来自 `src/index.css` 的 `@theme`。** TSX 里不写 hex，不写 `text-[13.5px]`。一次性的布局尺寸（`w-[450px]`）可以用任意值。颜色、字号、圆角、阴影 `conventions.test.ts` 会拦。

  ```tsx
  // Bad
  <small className="text-[13px] text-[#8a8a8a] hover:bg-[#e9e9e9]" />

  // Good
  <small className="text-sm text-muted hover:bg-hover" />
  ```

- **token 是预算。** 字号不超过 7 档，中性灰不超过 8 档。缺了先证明现有的不够，再加，并按用途命名（`hover`、`danger`、`accent`），不按色值命名。
- **状态写在属性上，样式用变体读它，不拼字符串。** 没有对应的 `aria-*` 时用 `data-*`。

  ```tsx
  // Bad
  <button role="switch" aria-checked={on} className={`h-5 w-8 ${on ? 'bg-ink' : 'bg-line'}`} />

  // Good
  <button role="switch" aria-checked={on} className="h-5 w-8 bg-line aria-checked:bg-ink" />
  ```

- **能点的就用 `<button>` 或 `<a href>`，三种反馈由 `src/index.css` 的 base 层统一给出：** 小手；悬停和键盘聚焦时，在按钮原有背景上叠一层 8% 的文字色（白底变灰，黑底变亮）；按下时缩到 0.97。组件里不写 `cursor-pointer`、`cursor-default`，也不写 `hover:bg-*`、`focus:bg-*`。选中态照常写（`aria-current:bg-hover`），悬停叠色会自动叠在它上面。不能点的时候用 `disabled` 或 `aria-disabled`，三种反馈会一起去掉。`<div onClick>` Biome 会拦，其余写法 `conventions.test.ts` 会拦。
- **占满一行的按钮（`w-full`）带圆角、离开卡片的边**：外面包一层 `p-1.5`（或 `mx-*`），背景是卡片里的一颗圆角块，不贴着卡片的边。贴边的方角背景一缩，两边会露出一道缝。铺满整张卡片的按钮（`after:inset-0`）自己不缩（`active:scale-none`），由卡片 `has-[button:active]:scale-97` 缩；整个对话框就是它的按钮（放大的图片）写 `active:scale-none`。`conventions.test.ts` 会拦。
- **点下去，结果要看得见。** 结果自己就在眼前的（开关翻过来、列表变了、窗口开了）不用另说；结果不在眼前的（复制、自动保存、存到别处），就在用户点的地方说一句，过两秒自己消失：用 `ui/useFlash`，比如按钮文字换成「已保存」。失败一定要说出来，不能只进 console。复制只走 `ui/useCopy`，菜单项写 `copy: 文本`，两者都会在原地显示「已复制」或「复制失败」（`conventions.test.ts` 会拦）。
- **添加、新建放在列表上面，不放在列表末尾。** 列表一长，末尾的按钮要滚到底才点得到。放在列表标题那一行的右边，或页面标题右边（`SettingsPage` 的 `actions`）；对话框里放在标题那一块，不跟着内容滚走。列表空着时，空状态里放同一个按钮。
- **重复的样式抽成组件，不导出 class 字符串常量。** 要的是 `<IconButton>`，不是 `circleBtn`。
- class 串写在一行，不在模板字符串里换行。
- 头像和它的装扮（`OutfitPiece.tsx`）、desk（`src/bot/desk/`）模型厂商的标志（`ModelLogo.tsx`）、备份服务商的标志（`BackupLogo.tsx`）和连接器的标志（`ConnectorLogo.tsx`）的图形和配色是插画内容，不受 token 约束。

## 动画

- **会出现、会消失的浮层，进场和退场都要有动画。** 对话框、菜单、弹出层、盖在界面上的提示都算，瞬间冒出、瞬间消失显得生硬。退场要等动画播完才能卸载，所以条件渲染外面包一层 `AnimatePresence`：

  ```tsx
  <AnimatePresence>
    {isOpen && <SettingsDialog onClose={close} />}
  </AnimatePresence>
  ```

- **对话框用 `ui/Dialog`，动画它自带**：缩放加淡入淡出，背景同时淡入淡出，调用方不再另写。没有直接包在 `AnimatePresence` 里时它会报错，嵌在另一个对话框里的也要自己包一层（`Dialog` 会拦）。
- **菜单和弹出层用 `ui/motion.ts` 的 `POP`**，不各写一份数值。正在退场的浮层设 `inert={!useIsPresent()}`，不然双击时第二下会落在正在消失的按钮上，把操作做两遍。
- 可能紧接着在别处重新打开的浮层（右键菜单）按打开的位置换 `key`：旧的淡出，新的同时出来，不复用旧的位置和状态。
- 减少动态效果由 `App` 里的 `MotionConfig reducedMotion="user"` 统一处理：关掉位移和缩放，只留淡入淡出，各处不用自己判断。

## 注释

- **默认不写注释。** 注释会过时，没人读，也检查不了。要解释的东西，靠改名字、拆函数、加类型让代码自己说清。
- **注释不为绕路辩护。** Agent 会写一行注释给临时补丁找理由，下一个 Agent 照着抄。要绕路、要破例，就改代码或改规范。不写 TODO、`shortcut:`，不留注释掉的代码。
- 只有三种例外，各写一行英文：
  - 代码改变不了的外部事实：平台、库或协议的怪行为。写不这样会出什么问题，不写代码在做什么。

    ```ts
    // lstat, not exists: a dangling symlink counts as present, so realpath fails instead of writing through it
    ```

  - 检查的上方写它守的是哪条规范，例如 `// AGENTS.md「目录」: ...`。
  - `biome-ignore` 后面写原因。
- 界面文案中英文都写，见「语言」。
