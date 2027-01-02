# NewBot 代码质量评审与整改方案

**评审快照**　2026-12-29 · `release/1.0.5` · `42a002f` · 桌面 package.json 版本 `1.0.4`  
**状态**　供决策。只做静态分析、公开资料调研和现有检查。所有改法与目标值均为提案，未改产品、测试、配置或现有目录。

## 先看结论

**保留现有架构。建议先批准两项小改动，做完就停下来评审。** 第一项把测试里靠位置猜含义的参数改成具名选项，第二项让新手指引读取页签规则时无需导入面板组件。第一项可以直接对照调用点，第二项可以检查实际依赖是否减少。

顶层进程划分清楚，有严格类型检查，产品行为有相当细的回归测试。沿着一项具体改动往下追，质量开始不均衡。比如只想了解一次任务的最终结论从哪儿取，要核对五处逻辑。要确认新手指引如何记住四个页签，又会读到整个面板组件。**主要问题是读者为搞懂一条规则需要额外知道多少事。**

| 判断 | 证据 | 决策 |
| --- | --- | --- |
| 顶层依赖值得保留 | 四个桌面源码目录之间的 1,094 处相对导入全部顺着约定方向。静态值导入未形成跨文件循环 | 保留 `shared / harness / electron / src` 和独立 `mobile` |
| 短函数常见，长度无法证明冗余 | 1,457 个顶层 `function` 声明中，1,271 个不超过 50 行，中位数 14 行。短函数中有些隔离了定时器、平台接口和业务差异 | 逐个判断能否省掉一次无意义的跳转，不设函数总数指标 |
| 少数经常改的入口承担多种决定 | 最近 60 个非合并提交里，`App.tsx` 改过 14 次，`ChatView.tsx` 11 次，`useHarness.ts` 9 次 | 从侧栏已读规则、提及返回、附件准备中一次挑一项 |
| 目录有局部拥挤 | `harness/` 顶层有 96 个源码文件，`src/settings/` 顶层有 75 个。用量页已形成独立的小组 | 想先改善目录观感，首选只移用量页 |
| 个别规范检查会迫使人重复判断 | 输入法组词时已提前返回，后面为满足逐行检查又判断了一次。导出检查只查其他文件里有没有同名词 | 先补能区分好坏写法的样例，再调整检查 |
| 手机端有独立问题 | 26 个聊天目录外的 Dart 文件导入聊天阅读文件，部分仅为跳页 | 把通用导航放到共同目录，不改设备通信 |

没有可比的同行项目样本，也没有陌生开发者的计时实验，给“第一梯队”或百分制评分会制造虚假的精确感。更有用的判断是，别人能不能靠目录找到入口，靠调用点看懂意图，靠测试知道哪些行为绝不能变。

**阅读路径**　想评估外部依据看第 1 节，想看数据看第 2 节，想看具体坏味道和改写看第 3、4 节，想看目标目录和分批实施看第 5、6 节。第 7 节说明检查结果和复核口径。

## 1　成熟团队如何组织代码

选取与本项目技术和问题直接相关的一手资料。VS Code 同样要处理 Electron 与浏览器边界。React、Flutter 各自解释适合本端的拆分方式。Google、Linux 和两位作者提供评审方法。下表最后一列是我在 NewBot 上的取舍。

| 来源 | 原作者的做法 | 对本项目的建议 |
| --- | --- | --- |
| Microsoft · VS Code | 以依赖层次和运行环境划边界，桌面、Web 各有入口，通用代码有明确位置。[源码组织](https://github.com/microsoft/vscode/wiki/source-code-organization) · [仓库内指引](https://github.com/microsoft/vscode/blob/main/.github/instructions/source-code-organization.instructions.md) | 保留现有四个根目录与 `main.tsx` 的环境选择。无需引入它的服务注册、注入体系或扩展机制 |
| David Parnas | 先列出可能变化、难以决定的设计细节，再让模块对外隐藏这些细节。[1972 年论文原文](https://www.cs.lafayette.edu/~gexia/cs301/resources/parnas.html) | “首条记录怎样表示委托”属于任务记录模块。“当前入口能否读、读不到怎么办”由各入口决定 |
| Google · 工程评审 | 先看设计与行为，再看复杂度、命名和测试。一次变更应能单独理解、验证和撤回。[评审要点](https://google.github.io/eng-practices/review/reviewer/looking-for.html) · [小变更](https://google.github.io/eng-practices/review/developer/small-cls.html) | 同一批不要同时搬文件、改状态机、改返回值。每批只解释一条改动理由 |
| Google · Angular 团队 | 目录围绕功能组织。一个概念可以包含几个紧密相关的小构件。[风格指南](https://angular.dev/style-guide) | 借用目录经验。用量图、口径和统计靠在一起，组件私有的小行仍和组件住一起 |
| Linux 内核维护者 | 函数长度要结合嵌套和复杂度判断。平铺分支与复杂控制流应区别看待。[编码风格第 6 节](https://docs.kernel.org/process/coding-style.html) | 50 行继续作为阅读提示。包含多组独立状态转换的组件优先于声明式注册表。保留仓库已有的 500 行检查 |
| Sandi Metz | 当共用代码需要不断加参数与分支才能照顾不同调用方，原抽象值得重新检查。[The Wrong Abstraction](https://sandimetz.com/blog/2016/1/20/the-wrong-abstraction) | 新手指引和面板共享合法页签，但旧值迁移含义不同。只合并前一部分 |
| React 团队 | 相关状态放在一起，能推导的值避免重复保存。Hook 应有明确用途，复杂的事件更新可以集中成纯函数。[状态结构](https://react.dev/learn/choosing-the-state-structure) · [自定义 Hook](https://react.dev/learn/reusing-logic-with-custom-hooks) · [Reducer](https://react.dev/learn/extracting-state-logic-into-a-reducer) | 先让一个地方拥有提及跳转及返回快照。避免把 `App` 原样搬进 `useApp` |
| Flutter 团队 | Compass 示例中，界面按功能划分，跨功能数据和通用界面另有归属。具体方案取决于应用。[架构案例](https://docs.flutter.dev/app-architecture/case-study) · [推荐实践](https://docs.flutter.dev/app-architecture/recommendations) | 保留手机工程的 `chat / devices / pairing / runtime / storage`，先解决设置为了跳页依赖聊天的问题 |
| Google · 测试与命名 | 测试应让读者看见与本例有关的条件。标识符要让新读者读懂，减少含混缩写。[单元测试](https://abseil.io/resources/swe-book/html/ch12.html) · [TypeScript 指南](https://google.github.io/styleguide/tsguide.html) | 测试允许少量自解释的重复。读 `setup` 应直接知道替换了哪个服务，避免回翻几千行 |

**落实到一次代码评审，我会问三件事。** 改同一条规则需要编辑几个地方？一个调用点有没有迫使我打开实现才能理解参数？去掉一个函数以后，调用者是否要亲自处理更多平台细节、状态或时序？这三件事比“文件变短了多少”更接近你的目标。

## 2　仓库实测

### 2.1　规模和分布

下表只计 Git 跟踪的 TS、TSX、Dart。桌面源码含演示与文案，剔除测试、基准和测试初始化。行数包含空行和注释。P95 表示按行数从小到大排列，至少 95% 的文件不超过该值。

| 目录 | 源码文件 | 源码行 | 文件中位行数 | P95 | 最长 | 测试文件数 | 测试行 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `src` | 387 | 39,793 | 68 | 319 | 499 | 100 | 16,314 |
| `harness` | 96 | 11,721 | 88.5 | 397 | 497 | 64 | 13,759 |
| `electron` | 44 | 5,587 | 87.5 | 396 | 485 | 30 | 6,205 |
| `shared` | 95 | 11,073 | 92 | 286 | 462 | 12 | 839 |
| **桌面合计** | **622** | **68,174** | **77** | **345** | **499** | **206** | **37,117** |
| `mobile/lib` 与 `mobile/test` | 81 | 19,521 | 228 | 469 | 671 | 42 | 8,083 |

- `shared/strings/` 下 62 个 TS 文件占 7,906 行，约为 `shared` 源码的 71%。`src/demo/` 另有 16 个源码文件、2,239 行。扣掉这两组，桌面还有 544 个源码文件、58,029 行。按总行数去砍 `shared` 很容易把本地化当成业务复杂度。
- 桌面 622 个源码文件中只有 12 个达到 450 行，全部符合现有 TS/TSX 文件上限。最长的两个测试文件 [agent.test.ts](../harness/agent.test.ts) 和 [App.test.tsx](../src/App.test.tsx) 分别是 5,552 和 2,982 行。测试文件目前不受上限约束，真正值得改的是查找场景和理解准备条件的成本。
- 桌面顶层 `function` 声明的长度分布如下。一个 React 组件的 JSX 和一个工厂的内部方法都算在其跨度里。箭头函数、对象方法和嵌套回调不在这个分母里，因此无法据此断言所有函数都很短，或统计冗余率。

| 行数 | 1–10 | 11–50 | 51–100 | 101–200 | 201 及以上 |
| --- | ---: | ---: | ---: | ---: | ---: |
| 声明数 | 541 | 730 | 125 | 37 | 24 |

### 2.2　依赖是否有秩序

`→` 表示左侧导入右侧。统计单位是相对导入或再导出语句，一条可含多个名称。

```text
src      → shared   728
harness  → shared   232
electron → shared    92
electron → harness   42
```

四个目录内外合计 3,029 条，其中 2,387 条为静态值引用，635 条为显式纯类型引用，7 条为字面量动态导入。只按静态值引用构图，**没有发现相互可达的多文件组**。把类型和动态导入也加入，出现 10 组。举例说，[measure.ts](../src/settings/measure.ts#L4) 要用 `tokenLabel`，[usageFormat.ts](../src/settings/usageFormat.ts#L3) 只回引 `Measure` 类型。类型导入在输出时消失，不应拿这组关系当作运行时初始化故障。[TypeScript 类型导入说明](https://www.typescriptlang.org/docs/handbook/release-notes/typescript-3-8.html)

`src/ui` 没有直接导入 `src` 下的业务子目录。更值得留意的是领域之间的引用。排除演示来源、根目录和通用 UI 后，兄弟目录之间有 73 条引用，其中 7 条指向 `.ts`。扩展名只能帮忙筛选，`.tsx` 同样可能导出业务值，`.ts` 也可能只提供类型。第 4.1 节给出逐项核实的例子。

### 2.3　经常改哪里

从快照回看最近 60 个非合并提交，范围 `1455ccc` 至 `42a002f`，作者日期覆盖 12 月 21 日至 29 日。每个提交命中同一文件只算一次。近期集中做手机接入和版本工作，这个窗口只用于安排阅读优先级。

| 文件 | 触及提交数 | 我读到的信号 |
| --- | ---: | --- |
| [preload.ts](../electron/preload.ts)、[bridge.ts](../shared/bridge.ts)、[handlers.ts](../electron/handlers.ts) | 15、14、13 | 前两者同改 12 次。跨进程契约本来就会联动，值得检查传递是否精确 |
| [App.tsx](../src/App.tsx#L79) | 14 | `App` 跨 415 行，文件有 48 条项目内引用。要区分组装与业务决定 |
| [ChatView.tsx](../src/chat/ChatView.tsx#L76) | 11 | 362 行组件里有发送、选区、返回、拖放。只动一个可独立验证的行为 |
| [agent.ts](../harness/agent.ts#L73)、[useHarness.ts](../src/useHarness.ts#L48) | 10、9 | 两端入口各自承担异步协调，跨端查找成本高 |
| [AGENTS.md](../AGENTS.md#L112) | 24 | 术语表兼写产品说明。功能发展会频繁触及规范文件，值得分离阅读路径 |

这些是变更频率，不能直接推导出缺陷率、团队水平或运行速度。

## 3　代码风格与冗余清单

以下按阅读时遇到的问题分类。每条都区分已有事实和建议。代码块里的改写只展示意图。

### 3.1　空参数迫使读者回翻定义　｜　首选试点 A

[agent.test.ts 第 80–107 行](../harness/agent.test.ts#L80-L107) 的 `setup` 接受模型与四个可覆盖项。275 个直接调用里有 217 个只传模型，25 个把第二个参数显式写为 `undefined`。[第 704 行](../harness/agent.test.ts#L704) 连续跳过两个参数。[第 2545 行](../harness/agent.test.ts#L2545) 为传入编程 Agent，甚至重新写了一次默认的 `choicesOf()`。

**当前写法**

```ts
setup(main, undefined, undefined, choicesOf({ [KIMI.model]: chat }))
setup(model, undefined, twoServers().mcp, choicesOf(), agents)
```

**建议写法**

```ts
setup(main, { models: choicesOf({ [KIMI.model]: chat }) })
setup(model, { mcp: twoServers().mcp, codingAgents: agents })
```

保留必传的 `model`，其余四项通过可选对象传入。默认值留在 `setup` 内按次创建，`limits` 仍然传函数。217 处简单调用无需修改，其余 58 处逐个迁移。只动这一份测试文件，先不拆套件。每个用例仍有独立临时目录，同一个用例里的多次重启仍打开原库。验收看 25 处空位消失、用例名称和断言都保留。

同类生产代码在 [prompt.ts 第 338–348 行](../harness/prompt.ts#L338-L348)。`taskSystem` 有 9 个形参，包括默认时间。[测试里的调用](../harness/prompt.test.ts#L63) 更容易看出问题。

```ts
taskSystem(state, bot, [], [], [], undefined, undefined, false)
```

建议将后三组能力和运行选项改为具名参数，和调用处旁边的 [runTurn 与 workTools](../harness/tasks.ts#L291-L314) 保持一致。`mcpServers`、`codingAgents`、`cliToolRules`、`isOkrOn` 继续必传，避免漏传时静默关掉能力。只把确实可缺省的 `flow`、`miniApp`、`now` 作为可选字段。生产改动单独评审，用固定时间逐字比较提示词、换行和段落顺序。这里不改任何模型指令。

### 3.2　两个转发函数，一个可以删，一个必须留　｜　碰到时清理

[App.tsx 第 373 行](../src/App.tsx#L373) 与 [AbilityDialog.tsx 第 50 行](../src/bot/AbilityDialog.tsx#L50) 正好构成对照。

```tsx
onReview={(botId, isOn) => harness.setDutyReview(botId, isOn)}
onReview={(isOn) => onReview(bot.id, isOn)}
```

第一行可以直接写成 `onReview={harness.setDutyReview}`。签名相同，[原方法](../src/useHarness.ts#L338-L344) 不读取 `this`，失败处理也还在。第二行补入弹窗所属的 Bot，避免调用方自己判断归属，应保留。尤其不要把方法改成直接传 `bridge.setDutyReview`，那会绕开原有错误显示。

另一个容易误删的短组件是 [TaskRow.tsx 第 19–27 行](../src/task/TaskRow.tsx#L19-L27) 的 `TickingRow`。它让未结束的任务订阅时钟，已结束的任务直接使用结束时间。内联时如果所有行都订阅时钟，会扩大每秒更新范围。这样的短组件应当留下。

### 3.3　同一个安装状态用了两套名字　｜　随连接器维护

[bridge.ts 第 426–431 行](../shared/bridge.ts#L426-L431) 定义 `CodingAgentView`，又给相同形状起名 `CliToolView`。随后 [localPrograms.ts](../harness/localPrograms.ts#L46-L52) 在通用逻辑里使用前一个名字，[connectorEntries.ts](../src/settings/connectorEntries.ts#L5-L31) 也拿它表示两类程序。读者容易以为普通工具必须满足编程 Agent 的专属条件。

若二者共享的概念仍是“本机发现与安装状态”，可统一为 `LocalProgramView`，一次更新六个引用文件和相应术语。两种产品入口、启用策略、参数解析仍分开。若未来结构真有差异，再用各自的领域类型。用现有 [CLI 工具](../harness/cliTools.test.ts)、[编程 Agent](../harness/codingAgents.test.ts) 和 [连接器界面](../src/settings/ConnectorsSettings.test.tsx) 测试核对。收益有限，不单独发起全仓改名。

### 3.4　检查规则让同一个条件写了两遍　｜　先保住输入法行为

[MainModelPicker.tsx 第 125–132 行](../src/settings/MainModelPicker.tsx#L125-L132) 的同一处理器里先提前返回，随后又在 Enter 分支检查同一条件。

```ts
if (event.nativeEvent.isComposing || !list.current) return
const panel = list.current
const current = results[active]
if (event.key === 'Enter' && !event.nativeEvent.isComposing) {
```

[conventions.test.ts 第 176–191 行](../conventions.test.ts#L176-L191) 逐行查找 `isComposing`，所以直接清掉第二次判断会导致检查失败。这也说明肉眼看见重复，未必是作者缺乏自律。

**建议先验证检查本身。** 补正反例，覆盖同一事件已在前面返回、漏保护、保护写在另一个分支或另一个事件。若无法可靠识别控制流，保留现有检查和这处重复，等有明确的公共键盘入口时一并处理。避免用改写比较符、取别名或忽略文件来躲检查。[现有行为测试](../src/settings/ModelSettings.test.tsx#L460-L471) 已覆盖组词时按 Enter、Escape 和组词后确认，改完还要手测中文输入法。

### 3.5　注释开始落后于代码　｜　随所在文件清理

[ChatView.tsx 第 456–464 行](../src/chat/ChatView.tsx#L456-L464) 连续放了两段说明。第一段讲加号菜单，下面紧跟的函数却是 `placeholderOf`，真正的 `composerMenu` 在后面。建议删去错位说明，第二段也可由参数和分支直接表达。

值得保留的是 [miniAppRuns.ts 第 103 行](../src/miniApp/miniAppRuns.ts#L103) 对 iframe 顺序的说明。它记录了调整 DOM 顺序会导致页面重载的外部约束。未来的人看见这个限制，才知道为什么不能把浮窗数组顺手重新排序。

### 3.6　形式相似，但暂时分开更清楚

| 两处代码 | 相同点 | 必须保留的区别 |
| --- | --- | --- |
| [DutyTab](../src/bot/DutyTab.tsx#L171-L183) 与 [OkrOverview](../src/bot/OkrOverview.tsx#L26-L46) | 都收集每条 KR 的最新状态并计数 | 摘要只突出落后和风险，概览展示各状态。已有 `VerdictLabel`。若将来第三处也统计，优先复用数据计算，避免用多个开关合并两张卡 |
| [TaskRow](../src/task/TaskRow.tsx#L28) 与 [TaskHistoryRow](../src/task/TaskHistoryRow.tsx#L27) | 打开同一任务的按钮结构相似 | 一个显示动态进度和用时，一个强调结果、来源和结束时间。复用现有 `TaskMark` 即可 |
| [Claude 与 CodeBuddy 适配](../harness/claudeCli.ts#L5-L44) | 都使用 `parseClaude` | 恢复会话分别使用 `--resume` 和 `-r`。不用为了节省几行给命令参数增加平台分支 |

对于新函数，最简单的审核方式是试着把它内联一次。若调用者只少了一次跳转，且参数、时序、错误、生命周期和含义都没变，可以删。若调用者因此要理解一个新的业务概念，就把函数留下，必要时改名。

## 4　结构问题与具体改法

### 4.1　新手指引为了四个页签依赖整个面板　｜　首选试点 B

[BotPanel.tsx 第 38–48 行](../src/bot/BotPanel.tsx#L38-L48) 同时定义了合法页签、旧值回退、文字和图标。三个文件为了读取配置在运行时导入组件，其中 [guideState.ts](../src/guide/guideState.ts#L19) 和 [coach.ts](../src/guide/coach.ts#L24) 还各自写了 `PanelTab.unwrap().options`。第三个是 [usePanelNav.ts](../src/bot/usePanelNav.ts#L5-L9)。

**一个可核对的小实验。** 从三个文件分别沿静态值导入做去重遍历，再在内存中忽略通向 `BotPanel.tsx` 的那条边。不改磁盘文件。结果不含起点和外部包。

| 起点 | 当前可达的项目文件 | 去掉该边后 | 其中经这条边才可达的 TSX 文件 |
| --- | ---: | ---: | ---: |
| `guideState.ts` | 175 | 69 | 60 |
| `coach.ts` | 175 | 65 | 60 |
| `usePanelNav.ts` | 177 | 2 | 60 |

三行的 TSX 大量重合，不能相加。该实验仅描述源码依赖。新模块本身也会计入未来的文件数。打包器会裁剪代码，这些数值不能换算为首屏耗时、包体或实际阅读文件数。

**拟议的共同模块**放在两个领域的共同上层 `src/panelTab.ts`，只依赖现有的 Zod。一个有序列表提供 ID，组件按 ID 配置标签和图标。引导不再了解 schema 包了几层。

```ts
export const PANEL_TABS = ['feed', 'abilities', 'custom', 'library'] as const
export const PanelTab = z.enum(PANEL_TABS)
  .catch(({ input }) => (input === 'miniApps' ? 'library' : 'feed'))
export type PanelTab = z.infer<typeof PanelTab>
```

- `BotPanel` 依序绘制这四项，用完整的 `Record<PanelTab, …>` 校验图标等元数据。保留当前 `switch` 的穷尽性检查。用到类型的 `App`、`BotBadge`、`BotDesk` 和 `useGuide` 直接引用新位置，不从旧组件转导。
- 只共享有效页签和顺序。上次打开的旧 `miniApps` 需要落到资料库，见 [MiniApps.test.tsx](../src/miniApp/MiniApps.test.tsx#L48-L59)。旧引导记录里的 `miniApps` 要过滤掉，不能自动算用户访问过资料库，见 [guideState.test.ts](../src/guide/guideState.test.ts#L15-L20)。这两种迁移必须同时保留。
- 验收时从 `guideState` 和 `coach` 均无法沿静态值依赖到达 `BotPanel`。核对 [引导顺序](../src/guide/coach.test.ts#L46-L64)、四项完成、未知值回退、重启恢复，跑桌面检查、同机性能对照并实测面板。只加一个共同模块，不新建全局配置层。

另一个更小的目录问题是 [DismissedSettings.tsx](../src/settings/DismissedSettings.tsx#L7) 直接依赖 [sidebarState.ts](../src/sidebar/sidebarState.ts#L201-L211) 来算剩余天数。可将 `daysLeftOf` 与它的时间单位移到已有的 [shared/sidebar.ts](../shared/sidebar.ts#L27) 中，靠近 `DISMISSED_KEEP_DAYS`，现有 `withoutExpired` 仍归侧栏。保留 [7 天取整和到期测试](../src/sidebar/sidebarState.test.ts#L183-L188)。这项与页签试点分开。

### 4.2　同一份任务记录，有九处在解释首尾含义　｜　后续收益最高的运行时改动

写入点在 [tasks.ts 第 110 行](../harness/tasks.ts#L110)。`Store` 提供的是 [按序号读取和读取末条](../harness/store.ts#L304-L311)，调用方还要自己解释哪一条才有业务意义。

| 谁在读 | 共同判断 | 该入口自己保留什么 |
| --- | --- | --- |
| [执行任务](../harness/tasks.ts#L268-L271) | 第 1 条且 `kind === 'from-bot'` | 缺失时用空字符串 |
| [手机重复委托](../harness/mobileJob.ts#L39-L48) | 同上 | 前面的资格核对，缺失时直接返回 |
| [查看来源](../harness/mobileWorkspace.ts#L231-L241)、[生成例行任务](../harness/mobileWorkspace.ts#L338-L342) | 同上，两处 | 不符合条件时报错，保留原有预览与版本确认 |
| [桌面展开任务结论](../harness/agent.ts#L461-L468) | 完成且末条为 `bot` | 先核实发起聊天、结果序号与任务归属，缺失时给出对应错误 |
| [条件跟进](../harness/followUps.ts#L53-L68) | 同上 | 预览裁剪和跟进状态更新 |
| [手机进度](../harness/mobileSession.ts#L70-L81)、[引用结论](../harness/mobileSession.ts#L221-L226)、[任务详情](../harness/mobileWorkspace.ts#L243-L260) | 同上，三处 | 分别显示摘要或 `null`，拒绝无效或过长引用，详情缺失时给空文本 |

**拟议改法。** 让 `harness/taskTranscript.ts` 只回答两个问题。以下为接口草案，使用现有类型和查询。

```ts
export function taskInstruction(store: Store, taskId: string): string | undefined {
  const [first] = store.range(taskId, 1, 1)
  return first?.kind === 'from-bot' ? first.text : undefined
}

export function taskConclusionText(store: Store, task: Task): string | undefined {
  if (task.status !== 'done') return
  const last = store.lastEntry(task.id)
  return last?.kind === 'bot' ? last.text : undefined
}
```

这次会**增加两个函数**，却能把四份首条判断和五份末条判断各收为一份。调用者不再接触 `1, 1` 或猜结尾的记录种类。禁止用 `if (!text)` 混淆空文本和不存在。保留原入口所有归属和授权检查，并在读取前完成。绝不能倒着找最近一条 Bot 发言代替末条，进度可能被当成结论。

按首条、末条分两次评审。先用现有行为测试固定空文本、首条缺失、任务未完成、末条非 Bot、错误归属、长结论、重启、手机引用和例行任务复用。现成依据有 [展开与重启](../harness/agent.test.ts#L2717-L2790)、[手机引用](../harness/agent.test.ts#L4607-L4609)、[将报告设为例行任务](../harness/agent.test.ts#L4894-L4903)、[跟进核实](../harness/followUps.test.ts#L157)。补缺的用例，保持按序号或末条读取，不读整段历史，不设缓存，不改协议。若某入口需要不同的判定，就让该差异留在入口。

### 4.3　三个大入口，各切一个具体行为　｜　中高风险，逐个做

| 入口 | 当前要来回对照的代码 | 最小整理方式 | 不可改变的行为 |
| --- | --- | --- | --- |
| [App](../src/App.tsx#L79-L141) | 初始化时移除过期项和处理已读，选中时更新两边已读，收到消息时按窗口焦点加未读。[窗口重新聚焦](../src/App.tsx#L183) 又处理一次 | 先把“从甲切到乙，谁被标记为已读”放回已有 `sidebarState.ts`，用一个纯变换接收前后 ID 和时间。焦点、选中、面板导航等外部事件仍由组装层传入 | 保留函数式状态更新。不能把 [changeSidebar](../src/App.tsx#L177-L182) 的 `setSidebar(update)` 直接换成预演的 `next`，否则排队更新可能丢失。[相关测试](../src/App.test.tsx#L452-L556) |
| [ChatView](../src/chat/ChatView.tsx#L67-L146) | `Jump`、返回栈、跨 Bot 清理、分页恢复、[跳转和返回动作](../src/chat/ChatView.tsx#L174-L194) 相隔多处 | 只收拢“点击提及后能否返回、返回哪页”。将栈、目标和失效条件置于同一处，现有滚动与加载 Hook 继续执行 DOM 工作 | 侧栏选择清除不适用的返回路径，连续跳转按次返回，逐出后按原位置补页。不得给整个聊天换 `key` 来重置。[逐出后返回](../src/chat/ChatView.test.tsx#L517-L528) |
| [useHarness](../src/useHarness.ts#L69-L76) | 附件准备队列、[删除引用](../src/useHarness.ts#L102-L108)、[发送和清理](../src/useHarness.ts#L384-L424) 共享两份可变状态 | 只把每个 Bot 的附件准备和待发送引用归到同一个小工厂。保留同步受理结果、原事件订阅和拒绝处理 | 同一 Bot 按准备顺序发，另一个 Bot 不被阻塞。只等附件读取，不等上一条回复。失败恢复草稿，删掉的引用不发送，队列结束后释放。[发送顺序与删除](../src/App.test.tsx#L1557-L1613) |

不建议为了缩短 `App` 把所有回调藏进一个对象，再传给各领域。那样会让读者同时打开两层入口。若新模块只能列出 `App` 的大半个参数表才能工作，说明这次拆分没有找到独立职责，应缩回去。

### 4.4　跨进程接口里，声明和实际返回值有一处差别　｜　需单独决定

[AppBridge](../shared/bridge.ts#L34-L161) 有 100 个顶层成员，含 `mobileAccess`、`isMac`，并非 100 个同类 IPC。桌面源码中指向 `shared/bridge.ts` 的 157 条静态导入里有 122 条仅取类型。接口集中本身合理，关键是实现能否对得上。

以 `saveMiniAppData` 为例，[契约](../shared/bridge.ts#L52) 写 `Promise<void>`，[演示实现](../src/demo/demoBridge.ts#L255-L259) 没有返回值。[主进程处理函数](../electron/handlers.ts#L201-L202) 却直接返回 [运行时保存函数产生的时间戳](../harness/miniApps.ts#L122-L130)，经 [主进程注册](../electron/main.ts#L98-L99) 和 [preload](../electron/preload.ts#L42) 原样传递。[界面](../src/miniApp/MiniAppWindow.tsx#L72) 只处理失败。按 Electron 的调用语义可推断真实调用会收到一个数值。这是静态核对出的契约差异，没有观测到用户故障。[Electron 返回值说明](https://www.electronjs.org/docs/latest/api/ipc-main)

原因之一是 [Handler](../electron/handlers.ts#L68) 的结果为 `unknown`，[映射约束](../electron/handlers.ts#L374) 只限定可用键和通用函数形状。若以后决定以现有契约为准，可让这个 handler 调用保存函数后结束，单测验证返回值为 `undefined` 且数据落盘成功。内部工具还依赖 [时间戳](../harness/miniApps.ts#L90)，必须继续返回。只写 `() => void` 类型不能保证实现没有返回值。[TypeScript 对 void 的解释](https://www.typescriptlang.org/docs/handbook/2/functions.html)

**这可能改变 IPC 调用方收到的值，需要独立验证，先列为待决项，不放进纯整理。** 也不要为消掉显式转发，把 preload 改成任意频道都能调用的通用接口。保留每项操作的专用入口。[Electron 的上下文隔离指导](https://www.electronjs.org/docs/latest/tutorial/context-isolation)

### 4.5　存储工厂里，相关 SQL 和用法隔了约 260 行　｜　有相应维护需求再做

[store.ts](../harness/store.ts#L52) 共 497 行，`createStore` 跨 420 行。具体障碍是读用量时，预编译查询在 [131–143 行](../harness/store.ts#L131-L143)，调用和解析在 [398–412 行](../harness/store.ts#L398-L412)，删 Bot 清理用量又在 [447 行](../harness/store.ts#L447)。

可参照已有的 [libraryStore.ts](../harness/libraryStore.ts#L13) 和 [组装方式](../harness/store.ts#L322)，仅将用量语句和读写放在 `usageStore.ts`，保留原 `Store` 方法与同一个数据库连接。删除仍由 `deleteBot` 的事务编排。价格、聚合与显示规则仍在已有位置。避免新增一整套数据访问层。现有 [删除成功与回滚测试](../harness/store.test.ts#L666-L703) 可加一条失败时用量仍在的断言，再核对 [用量汇总](../harness/usage.test.ts)。不改 SQL 语义、表结构、迁移或事务边界。

### 4.6　手机端有两类彼此独立的问题

**通用导航放在聊天阅读文件。** [reading.dart](../mobile/lib/chat/reading.dart) 有 671 行。11–183 行处理跳页、选择、确认和编辑，185–211 行处理复制与时间，213 行起是气泡，303 行起是 Markdown，595 行起是阅读器。共有 31 个其他 Dart 源码文件导入它，26 个在 `chat/` 之外。[设备设置](../mobile/lib/settings/device_settings.dart#L57) 为了 `page<Device>` 和 `page<void>` 依赖聊天。这个例子比行数更能说明归属问题。

先移出通用跳页和对话框，保留对话框显示期间的有效性检查。只需要跳页的设备设置改用新位置。Markdown 仍由原文件负责，现有 [依赖检查](../mobile/test/boundaries_test.dart#L40-L65) 不放宽。下次再决定是否移动气泡。用 [阅读与长文测试](../mobile/test/chat/reading_test.dart#L18) 和 [设备设置测试](../mobile/test/settings_test.dart#L74) 验证。

**相同时间换算散落。** 9 个 Dart 源文件出现 10 次 `Duration(hours: 8)`。最值得先收拢的是 [面板](../mobile/lib/chat/panel.dart#L253-L256)、[回执](../mobile/lib/handoff/receipt.dart#L262)、[工作区](../mobile/lib/pairing/workspace.dart#L449-L452) 三处“毫秒时间戳转北京时间并显示到分钟”。用一个名称显式带单位的纯函数处理，保留现有输出格式。聊天使用[秒时间戳](../mobile/lib/chat/reading.dart#L187)，[用量查询](../mobile/lib/storage/phone_store.dart#L339-L355) 要算统计起点，不能把它们都塞进同一个格式化函数。保留 [跨年测试](../mobile/test/chat/messages_test.dart#L103)，补 UTC 15:59:59 到 16:00:00 的日界与秒、毫秒用例。未发现需要改变时区或协议的依据。

### 4.7　规范与实现有落差

1. **文件范围。** [500 行检查](../conventions.test.ts#L235-L244) 实际扫描四个目录的 TS/TSX，排除 `.test`。`src/index.css` 有 688 行，Flutter 的 `reading.dart` 有 671 行。规范写的是“源码文件”，检查范围更窄。建议写明各语言的实际范围。先按概念处理已知问题，不把现有检查放宽，也不把一个数字直接套用到 Dart。
2. **导出检查。** [第 218–233 行](../conventions.test.ts#L218-L233) 在其他文件中查找同名词。另一文件里恰好同名的局部变量、注释都可能算作命中。它是一道提醒，不能证明没有死代码。先为同名异物、别名导入、类型导入、动态入口、仅测试引用建立小样例。只有发现实际漏掉的对象再考虑替换实现。没有理由新装三套工具或删除仅测试引用的 API。
3. **目录检查。** [第 69–94 行](../conventions.test.ts#L69-L94) 核对顶层方向，`src` 内部一律视为同层。若做试点 B，先验证旧引导确实会带入面板，再用针对实际依赖的窄检查保护。不要用“所有兄弟目录都不得相互引用”的粗规则，现有跨领域组件组合是有意设计。
4. **规范的查找成本。** [AGENTS.md 第 112–215 行](../AGENTS.md#L112-L215) 包含 100 个术语条目，约占文件字符数的 65%。建议保留每个名词的简明定义、唯一出处和强制约束。把篇幅较长的交互过程与版本历史逐步移到已有专题文档，原处放链接。已有 [开发目录表](../README.zh-CN.md#L219-L240) 可以补一条真实阅读路径，无需再写一份平行的架构百科。规范调整单独审阅。

## 5　文件夹怎么整理

### 首选目录试点　用量页

判断一个目录值不值得建，我会先画出它的边界。`src/settings` 目前有 75 个直接位于该目录的源码文件。以下 11 个文件在组内共有 34 条直接相对引用，组外只有 [SettingsDialog.tsx 第 18 行](../src/settings/SettingsDialog.tsx#L18) 引入 `UsageSettings`。另有 3 个同组测试文件。用量页还依赖上层的通用设置控件，方向可以保持不变。

```text
src/settings/
  SettingsDialog.tsx           仍负责页面选择
  SettingsSection.tsx          多个设置页都用
  PickerButton.tsx
  usage/
    UsageSettings.tsx          唯一由组外导入的页面
    UsageOverview.tsx
    UsageBreakdown.tsx
    UsageDetail.tsx
    UsagePrices.tsx
    UsageChart.tsx
    ColumnTip.tsx
    measure.ts
    periods.ts
    usageFormat.ts
    usageStats.ts
    UsageSettings.test.tsx
    periods.test.ts
    usageStats.test.ts
```

**这次移动的价值是提高可发现性。** 想改用量图的人可以在一个目录里看完口径、分桶、图表和相关测试。移动本身不减少业务逻辑，也不会自动提升性能。建议把这 14 个文件连同相对路径、外部入口和 [术语表中的路径](../AGENTS.md#L162) 一次更新，保留原文件名，避免格式重排、顺手重构或新增 `index.ts`。验证移动前后解析到的是同一组依赖，外部只有页面入口，设置根目录源码从 75 个变为 64 个。

### 其余目录取舍

| 区域 | 现在的判断 | 后续触发条件 |
| --- | --- | --- |
| `harness/` | 96 个源码平铺，优先研究 [编程 Agent 命令适配](../harness/codingAgentClis.ts)。7 个具体适配文件，加 `codingAgentCli.ts`、`codingAgentClis.ts` 和 7 个测试，建议放入单层 `harness/agentClis/` | 当前组外只访问契约与清单，5 个外部文件有 7 条引用。下一次增改适配器时再做，届时同改 [术语路径](../AGENTS.md#L205)。保留通用程序发现和任务调度的现有位置 |
| `electron/` | 44 个源码，入口与平台处理易找。先保留 `main.ts`、`preload.ts`、`handlers.ts` 的位置 | 将来若一组平台功能能像用量页一样形成明确边界，再连同测试迁移。避免把所有东西塞进 `services/` |
| `shared/` | 文案已有按语言和领域组织的结构。保留协议和两端真正共用的类型 | 两个渲染端领域合用的页签定义放在 `src/` 已足够，无须扩大跨进程共享范围 |
| `src/index.css` | [339–681 行](../src/index.css#L339-L681) 集中描述工位动画，可参考已有 `chat/markdown.css`，让工位样式靠近 `bot/desk/` | 单独做样式整理时保留级联顺序，注意 [末尾减少动效规则](../src/index.css#L682-L688) 还覆盖工牌条码。核对桌面动效、减少动效、深浅色与产物，不改视觉设计 |
| `mobile/lib/` | `chat/reading.dart` 里通用交互要有独立归属 | 先移动跳页与对话框，按需要新建 `ui/navigation.dart`、`ui/dialogs.dart`。不设统一导出文件，不重排整个 Flutter 工程 |
| 测试 | [agent.test.ts](../harness/agent.test.ts#L197) 有 9 组顶层 `describe`，[App.test.tsx](../src/App.test.tsx#L24) 有 10 组 | 简化 `setup` 后再考虑把 [手机会话组](../harness/agent.test.ts#L4320-L5076) 迁到被测对象旁。`App` 测试先核对 [监听集合与模拟桥](../src/App.test.tsx#L154-L289) 的生命周期，避免每拆一份就复制一套模拟实现 |

**保留这几份项目内样板。**

- [taskProcess.ts](../harness/taskProcess.ts#L24-L57) 负责从一个事件算出下一份任务过程，[taskRecorder.ts](../harness/taskRecorder.ts#L27-L63) 负责何时写入、通知和清理。改步骤合并不用同时理解计时器。这种分工可以直接用于第 4 节。
- [chatHistories.ts](../src/chatHistories.ts#L7-L58) 让容量和回收策略住在同一处。[测试](../src/chatHistories.test.ts#L144-L239) 还覆盖尾页、失败重试、逐出后的迟到响应。整理发送队列时可以照这个方式确定所有权。
- [DecisionSource](../mobile/lib/pairing/decision_source.dart#L8) 把本机和电脑问题适配给同一个展示入口，各自保留身份、可用性和提交方式。这比在每个按钮里判断数据来源更容易扩展。

## 6　如果批准，我会怎样改

**默认建议只选 A 和 B，各评审一次。** 如果你最在意的是第一次打开目录的观感，可以把 C 提前，独立看移动差异。其余项目保留为以后改到相应功能时的候选。这里的风险按可能影响的行为估计，不表示已经存在故障。

| 顺序 | 变更范围 | 风险 | 怎么知道值得保留 |
| --- | --- | --- | --- |
| A　测试可读性 | 1 个测试文件。迁移 `setup` 的可选参数 | 低 | 25 处第二参数空位变为 0，217 处简单调用无需改，原用例和断言保留 |
| B　页签归属 | 1 个新模块，更新 8 个现有源码文件中的定义、引用和展示映射，另补检查及缺失测试 | 低至中 | 两处 `unwrap().options` 消失，三条为读取配置导入面板的运行时引用消失，两种旧值语义原样保留 |
| C　目录试点 | 只移动 11 个用量源码与 3 个测试，同步引用和路径说明 | 低 | 入口仍是 `UsageSettings`，外部不访问内部件。代码差异可按重命名核对，页面显示和口径完全一致 |
| D　任务记录 | 分开处理 4 处委托读取、5 处结论判定 | 中 | 每条规则有唯一实现，授权与错误策略仍在各入口，查询范围不增 |
| E　大入口 | 在侧栏、提及返回、附件准备中一次只选一项 | 中至高 | 一个决定的状态和转换可以在一处读完，无额外订阅、重读、串 Bot 或丢草稿 |
| F　手机独立批次 | 先三处相同时间格式，再独立迁移跳页和弹窗 | 中 | 毫秒格式只有一个实现，设备设置无需导入聊天阅读，现有通信与权限保持原样 |

### 每批的执行方式

1. **先固定现状。** 记录实际提交、构建和现有测试。纯重构先用旧实现也能通过的行为测试确定不变量。纠正结构问题时，补一条能让旧结构失败的针对性检查。真正修 bug 才加入复现故障的失败用例。
2. **一次只做一件事。** 移动文件与修改逻辑分开。保留能解释规则的函数，删除纯转发。若为了共用又增加多组模式开关、透传更多数据、重复持有状态，暂停该项，缩小范围。每批可以独立撤回。
3. **验证用户可见结果。** 桌面执行 `npm run check`。涉及面板、渲染、聊天、侧栏、历史或 IPC 的批次，改动前后同机跑 `npm run perf`，并在真实应用按改动路径操作。涉及分页、缓存上限、随 Bot 数量增长的计算或发版时按 [现有验收规则](../docs/performance.md) 跑 `npm run perf -- --all`，后台或缓存生命周期按要求长测。原有样本和预算保持不变。
4. **核对工作量。** 页签和文件移动不应新增 SQLite 查询、IPC 或缓存。任务记录仍只取指定序号或末条。切换只取尾页、热切换不重读，旧页由用户操作触发。发送准备只随尚未准备完的附件和待发引用增长，按 Bot 隔离，结束即回收。报告点击到正确末条可读、字符落在正确 Bot、长任务、节点和内存变化。未实测前不宣称提升。
5. **手机分开验证。** 按 [交接表](../docs/mobile.md) 区分本机会话、共享会话和单独授权的电脑执行。运行格式、分析和 Flutter 测试。导航变更要在设备上检查返回、取消和有效性变化。没有理由改消息格式、授权范围或版本兼容。
6. **最后做一次读者验证。** 请未参与改动的人在同一版本里找出“旧页签如何恢复”“任务结论在哪判定”“用量按哪种口径统计”。记录第一次打开的文件、返回查找的次数、能否指出对应测试。与改动前同题对比。若只是少了几行却多走两层，撤掉那次拆分。

### 建议明确排除

- 全仓重排、换框架、加状态库、引入代码生成、把每个目录都做成包。
- 给所有函数加 50 行硬限制，按组件数量考核，按文本相似度批量合并，或全仓清空注释。
- 在整理中改变交互、视觉、提示词、数据库、设备协议、权限、模型选择或发布配置。第 4.4 节的 IPC 差异单独决策。

## 7　验证记录与复核方法

| 已执行 | 本次结果 |
| --- | --- |
| 根目录 `npm run check` | 退出码 0。Biome 检查 885 个文件，TypeScript 构建检查通过。Vitest 208 个测试文件通过、1 个跳过，2,902 项通过、3 项跳过。日志有 jsdom 的 Canvas `getContext` 未实现提示 |
| `mobile` 下 `dart format --output=none --set-exit-if-changed lib test tool` | 退出码 0。130 个文件，0 个改动 |
| `flutter analyze --no-pub` | 未发现问题 |
| `flutter test --no-pub --reporter expanded` | 231 项通过 |
| Git 与源码 | 评审开始时工作区干净。只新增本报告，未修改既有跟踪文件，未提交。摘要 PDF 放在仓库外 |

**如何理解检查。** 桌面测试数包含仓库根目录和性能脚本的测试，表 2.1 只统计四个目录。3 个跳过项与 [DeepSeek 在线测试](../harness/live.test.ts#L18) 及 [两个 Windows 条件测试](../harness/command.test.ts#L43-L51) 的条件相符。测试通过数不代表覆盖率。没有修改运行代码，没有启动应用、重跑性能基线、做手机真机验收或发布构建。本报告不作性能或功能验收结论。

**统计如何复核。**

- 版本基准为 `42a002f462756d08bc9e684a1c286a2a7723586c`。以 `git ls-files -z` 列出该快照的跟踪文件。桌面取 `src/`、`shared/`、`harness/`、`electron/` 中的 `.ts` 和 `.tsx`，把 `.test.ts(x)` 单列，另排除两个 `.bench.ts` 和 `src/testSetup.ts`。手机按 `mobile/lib`、`mobile/test` 中跟踪的 Dart 文件分组。行数按去掉文件尾部空白后分行计算。生成物、第三方包、未跟踪草稿不计。原生 iOS、Android、C#、构建与发布脚本未逐行审阅。
- 使用当前安装的 `rolldown/experimental` 的 `parseSync` 读取语法树，统计有函数体且没有外层函数的 `FunctionDeclaration`，按起止物理行包含两端计数。用 `ImportDeclaration`、带来源的再导出及字面量 `ImportExpression` 解析项目内相对路径，显式纯类型语句单列，含值的混合导入计为值。静态图不含动态导入、外部包和资源。通过互相可达性查找多文件环。未把类型环、打包后的依赖或运行时调用混在一起。
- 用量页组按第 5 节的文件清单核对，34 条指 11 个源码文件之间的有向引用，组外计入桌面其他源码及测试，组内 3 个测试不算外部调用。`setup` 统计直接调用表达式。手工复核代表性代码，未把每一个文件逐行评审。
- 可在该提交执行以下只读命令，核对高频变更和几个关键样本。历史统计按 Git 默认遍历顺序选取非合并提交，不含当前未提交的报告。

```sh
git log -60 --no-merges --format= --name-only 42a002f | sort | uniq -c | sort -rn | head -25
git grep -n -F 'PanelTab.unwrap().options' 42a002f -- src
git grep -n -E 'store\.(range\(.*1, 1|lastEntry\()' 42a002f -- harness ':!*.test.ts'
git grep -l -F "import 'package:new_bot_mobile/chat/reading.dart'" 42a002f -- mobile/lib
git grep -n -F 'Duration(hours: 8)' 42a002f -- mobile/lib
```

**最终建议**　先看 A 的调用点是否一眼能懂，再看 B 是否让指引脱离界面组件。两项都值得保留，再扩到目录和任务记录。这样你可以用实际差异决定清理尺度，不必一次接受整套重构。
