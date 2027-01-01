import { AnimatePresence, MotionConfig } from 'motion/react'
import { useReducer, useState, useSyncExternalStore } from 'react'
import { BotId, MAIN_BOT_ID } from '../shared/bot'
import type { AppBridge } from '../shared/bridge'
import { latestVersion, type MiniApp } from '../shared/miniApp'
import type { SidebarState } from '../shared/sidebar'
import type { ModelServicesView } from '../shared/modelServices'
import { AbilityDialog, type OpenedAbility, openedSkill } from './bot/AbilityDialog'
import type { DutyPage } from './bot/DutyDialog'
import { BotPanel } from './bot/BotPanel'
import { BotActivityContext, useBotActivities } from './bot/botActivity'
import { CustomTab } from './bot/CustomTab'
import { usePanelNav } from './bot/usePanelNav'
import { ChatView } from './chat/ChatView'
import { createDrafts, fillWith, suggest } from './chat/drafts'
import { useIslandNotices } from './island/useIslandNotices'
import { useLibraryFile } from './library/useLibraryFile'
import { MiniAppHost } from './miniApp/MiniAppHost'
import { deleteMiniApp, EMPTY_RUNS, miniAppRuns, rectOf } from './miniApp/miniAppRuns'
import { NavigationContext, type TaskRef } from './NavigationContext'
import { TasksContext } from './TasksContext'
import { Preferences } from './preferences'
import { ConnectionBanner } from './remote/ConnectionBanner'
import { PhoneSheet } from './remote/PhoneSheet'
import { PhoneTitle } from './remote/PhoneTitle'
import { RemovedPage } from './remote/RemovedPage'
import type { ConnectionStore } from './ugnas/ugnasWire'
import { ReplyNotice } from './remote/ReplyNotice'
import { PhoneBotList } from './sidebar/PhoneBotList'
import { PhoneModelSettings } from './ugnas/PhoneModelSettings'
import { SkillFilesDialog, type SkillFilesTarget } from './skills/SkillFilesDialog'
import { SkillsContext } from './skills/SkillsContext'
import { useSkillUpload } from './skills/useSkillUpload'
import { createPromptDrafts } from './bot/promptDrafts'
import { createBot, renameBot, setBotAvatar, setBotLook, setBotOutfit } from './sidebar/sidebarState'
import { Icon } from './ui/Icon'
import { IconButton } from './ui/IconButton'
import { useDocumentTheme } from './ui/useDocumentTheme'
import { usePersistentState } from './ui/usePersistentState'
import { useReadOnMount } from './ui/useReadOnMount'
import { useHarness } from './useHarness'
import { strings } from '../shared/strings'

// the chat open on this phone survives the page starting over after the connection came back
const OpenBotId = BotId.nullable().catch(null)
const PREFERENCES = Preferences.parse(undefined) // a phone has no settings: the ones a computer starts with

interface Props {
  bridge: AppBridge
  connection: ConnectionStore
  initialSidebar: SidebarState
}

/** A paired phone's app: the bot list, a chat opened from it, its panel as a sheet. The settings stay on the computer. */
export function PhoneApp({ bridge, connection, initialSidebar }: Props) {
  const [sidebar, setSidebar] = useState(initialSidebar)
  const [openId, setOpenId] = usePersistentState('phoneBotId', OpenBotId)
  const [isPanelOpen, setIsPanelOpen] = useState(false)
  const panelNav = usePanelNav(() => setIsPanelOpen(true))
  const [skillFiles, setSkillFiles] = useState<SkillFilesTarget | null>(null)
  const [ability, setAbility] = useState<OpenedAbility | null>(null)
  const [unread, setUnread] = useState<Record<string, number>>({})
  const [isSettingsOpen, setIsSettingsOpen] = useState(false)
  const [services, setServices] = useState<ModelServicesView | null>(null)
  // 模型服务在手机上也能配：没有它助手不能回复，所以这里读一次，未配置时提示去设置
  useReadOnMount(
    () => bridge.getModelServices(),
    setServices,
    () => {},
  )
  const [drafts] = useState(createDrafts)
  const [promptDrafts] = useState(createPromptDrafts)
  const [runs, dispatchRuns] = useReducer(miniAppRuns, EMPTY_RUNS)
  const status = useSyncExternalStore(connection.subscribe, connection.get)
  useDocumentTheme(PREFERENCES)
  const activity = useBotActivities()
  const notices = useIslandNotices()
  const bot = sidebar.bots.find((candidate) => candidate.id === openId)
  const shownId = bot?.id ?? MAIN_BOT_ID // on the list no chat is open: the harness reads and reports into the main bot's

  const openBot = (id: string) => {
    setOpenId(id)
    setIsPanelOpen(false)
    panelNav.showList()
    setUnread(({ [id]: _seen, ...rest }) => rest)
    notices.seen(id)
  }
  const backToList = () => {
    setOpenId(null)
    // the computer may have renamed, added or moved bots meanwhile; offline, the banner already says why nothing changes
    bridge.getSidebar().then(
      (saved) => saved && setSidebar(saved),
      () => {},
    )
  }
  const fill = (id: string, text: string) => {
    setIsPanelOpen(false)
    drafts.edit(id, fillWith(text))
  }
  const harness = useHarness(bridge, {
    activeId: shownId,
    isPanelOpen,
    viewedTask: bot ? panelNav.task : null,
    drafts,
    sidebar,
    canSave: false, // the computer keeps the sidebar: a phone reads it and never writes it back
    isDebug: false,
    onBotCreated: (created) => setSidebar((state) => createBot(state, created)),
    onBotRenamed: (id, name) => setSidebar((state) => renameBot(state, id, name)),
    onBotMoved: () => {}, // a phone lists bots without sections
    onBotDismissed: () => {}, // the computer keeps the sidebar; the phone's list catches up when it reloads
    onEntry: (id, entry, before) => {
      if (entry.kind !== 'bot' || id === bot?.id) return
      setUnread((counts) => ({ ...counts, [id]: (counts[id] ?? 0) + 1 }))
      notices.onEntry(id, bot?.id ?? '', entry, before, false, null, harness.thread(id)) // only another bot's reply: no island says it woke
    },
    onTrace: () => {},
    onRoutines: () => {},
    onBusy: activity.onBusy,
    onOpenBot: openBot,
  })
  const thread = harness.thread(shownId)
  const thumbUrl = (app: MiniApp) => bridge.miniAppUrl(shownId, app.id, latestVersion(app).version, app.dataAt)
  const library = useLibraryFile(bridge, shownId, thread.panel.library, harness.loadLibrary)
  const skillUpload = useSkillUpload(shownId, bridge)
  const answerDuty = (offer: string, isAccepted: boolean, isReviewOn: boolean) =>
    bridge.answerDutyOffer(shownId, offer, isAccepted, isReviewOn)
  const openMiniApp = (miniAppId: string, from: Element) => {
    if (!bot) return
    setIsPanelOpen(false)
    dispatchRuns({ kind: 'open', botId: bot.id, miniAppId, at: Date.now(), origin: rectOf(from) })
  }
  const front = runs.runs.find((run) => run.status === 'front')
  const viewing =
    front && front.botId === bot?.id ? thread.panel.miniApps.find((app) => app.id === front.miniAppId) : undefined
  const navigation = {
    openBot,
    openMessage: (id: string) => openBot(id),
    openDuty: (dutyBotId: string, page: DutyPage) => setAbility({ kind: 'duty', botId: dutyBotId, page }),
    openFlow: (flowBotId: string, flowId: string) => setAbility({ kind: 'flow', botId: flowBotId, flowId }),
    openFlows: panelNav.openFlows,
    openSkill: (skillBotId: string, name: string) => setAbility(openedSkill(shownId, { botId: skillBotId, name })),
    openSkillFiles: setSkillFiles,
    openMiniApp,
    openTask(ref: TaskRef | null) {
      if (ref && ref.botId !== bot?.id) openBot(ref.botId)
      panelNav.openTask(ref)
    },
  }
  const notice = notices.current
  const replyBot =
    notice?.kind === 'reply' ? sidebar.bots.find((candidate) => candidate.id === notice.botId) : undefined

  if (status === 'removed') return <RemovedPage />
  return (
    <MotionConfig reducedMotion="user">
      <BotActivityContext value={activity.activities}>
        <NavigationContext value={navigation}>
          <TasksContext value={{ ...harness.tasks, collaborations: undefined, answerCollaboration: undefined }}>
            <SkillsContext value={{ reader: bridge, manager: bridge, upload: skillUpload }}>
              <div data-list={!bot || undefined} className="flex h-dvh flex-col overflow-hidden data-list:bg-side">
                {status === 'offline' && <ConnectionBanner />}
                {bot ? (
                  <div className="relative flex min-h-0 flex-1">
                    <ChatView
                      bot={bot}
                      sidebar={sidebar}
                      thread={thread}
                      streamedReplies={harness.streamedReplies}
                      bubbleColor={PREFERENCES.accent === 'bot' ? bot.color : undefined}
                      sendKey={PREFERENCES.sendKey}
                      attachmentUrl={bridge.attachmentUrl}
                      onOpenFile={(path) => library.open(path)}
                      onSend={(text, files, quoteSeq, onFailure) =>
                        harness.send(bot.id, text, files, quoteSeq, viewing?.id ?? null, onFailure)
                      }
                      onStopReply={() => harness.stopReply(bot.id)}
                      onDelete={(seqs) => harness.deleteMessages(bot.id, seqs)}
                      thumbUrl={thumbUrl}
                      viewing={viewing}
                      drafts={drafts}
                      island={(decisions) => (
                        <PhoneTitle
                          bot={bot}
                          bots={sidebar.bots}
                          thread={thread}
                          decisions={decisions}
                          onAnswerDuty={answerDuty}
                        />
                      )}
                      isPanelOpen={false}
                      onTogglePanel={() => setIsPanelOpen(true)}
                      onIgnoreAsk={(seq, isIgnored) => harness.ignoreAsk(bot.id, seq, isIgnored)}
                      onUploadSkill={(kind) => {
                        panelNav.openSkills()
                        void skillUpload.pick(kind)
                      }}
                    />
                    <IconButton
                      icon="arrowLeft"
                      label={strings().remote.back}
                      onClick={backToList}
                      className="absolute top-3 left-3 z-[3]"
                    />
                  </div>
                ) : (
                  <>
                    {services && services.chat === null && (
                      <button
                        type="button"
                        onClick={() => setIsSettingsOpen(true)}
                        className="mx-2 mb-2 flex items-center gap-2 rounded-lg bg-surface px-3 py-2.5 text-left text-sm text-soft"
                      >
                        <Icon name="cube" size={16} />
                        <span className="min-w-0 flex-1">{strings().ugnas.mobileSetup.modelNeeded}</span>
                        <Icon name="chevron" size={16} />
                      </button>
                    )}
                    <PhoneBotList
                      sidebar={sidebar}
                      thread={harness.thread}
                      unread={unread}
                      onOpen={openBot}
                      onSettings={() => setIsSettingsOpen(true)}
                    />
                  </>
                )}
              </div>
              <AnimatePresence>
                {bot && isPanelOpen && (
                  <PhoneSheet title={strings().remote.panelTitle(bot.name)} onClose={() => setIsPanelOpen(false)}>
                    <BotPanel
                      bot={bot}
                      bots={sidebar.bots}
                      thread={thread}
                      customTab={
                        <CustomTab
                          bot={bot}
                          thread={thread}
                          bridge={bridge}
                          onSuggest={(texts) => drafts.edit(bot.id, suggest(texts))}
                          promptDrafts={promptDrafts}
                        />
                      }
                      onPlanDuty={(text) => {
                        setIsPanelOpen(false)
                        harness.send(bot.id, text, [], null, null)
                      }}
                      onAnswerDuty={answerDuty}
                      tab={panelNav.tab}
                      task={panelNav.task}
                      ability={panelNav.ability}
                      isOkrOn={harness.isOkrOn}
                      onTab={panelNav.changeTab}
                      onAbility={panelNav.setAbility}
                      onFill={(text) => fill(bot.id, text)}
                      miniAppRuns={runs.runs.filter((run) => run.botId === bot.id)}
                      onDeleteMiniApp={(app) => deleteMiniApp(bridge, dispatchRuns, bot.id, app)}
                      thumbUrl={thumbUrl}
                      onToggleRoutine={(routineId, isEnabled) =>
                        harness.setRoutineEnabled(bot.id, routineId, isEnabled)
                      }
                      onOpenLibraryItem={(path) => library.open(path)}
                      onRename={(name) => setSidebar((state) => renameBot(state, bot.id, name))}
                      onPickLook={(look) => setSidebar((state) => setBotLook(state, bot.id, look))}
                      onPickAvatar={(avatar) => setSidebar((state) => setBotAvatar(state, bot.id, avatar))}
                      onPickOutfit={(outfit) => setSidebar((state) => setBotOutfit(state, bot.id, outfit))}
                    />
                  </PhoneSheet>
                )}
              </AnimatePresence>
              <AnimatePresence>
                {isSettingsOpen && services && (
                  <PhoneModelSettings
                    bridge={bridge}
                    services={services}
                    onServicesChange={setServices}
                    onClose={() => setIsSettingsOpen(false)}
                  />
                )}
              </AnimatePresence>
              <AnimatePresence>
                {skillFiles && (
                  <SkillFilesDialog target={skillFiles} reader={bridge} onClose={() => setSkillFiles(null)} />
                )}
              </AnimatePresence>
              <AnimatePresence>
                {ability && (
                  <AbilityDialog
                    opened={ability}
                    bots={sidebar.bots}
                    panelOf={(id) => harness.thread(id).panel}
                    isOkrOn={harness.isOkrOn}
                    onReview={(botId, isOn) => harness.setDutyReview(botId, isOn)}
                    onFill={fill}
                    onReveal={(skill) => bridge.revealSkill(skill.botId, skill.name)}
                    onClose={() => setAbility(null)}
                  />
                )}
              </AnimatePresence>
              <MiniAppHost
                runs={runs}
                dispatch={dispatchRuns}
                bridge={bridge}
                threadOf={harness.thread}
                botName={(id) => sidebar.bots.find((candidate) => candidate.id === id)?.name ?? id}
                onEditInChat={(run, app) => {
                  openBot(run.botId)
                  fill(run.botId, strings().app.editMiniApp(app.name))
                }}
              />
              <ReplyNotice
                reply={
                  notice?.kind === 'reply' && replyBot ? { id: notice.id, bot: replyBot, text: notice.text } : undefined
                }
                onOpen={openBot}
                onDismiss={notices.dismiss}
              />
            </SkillsContext>
          </TasksContext>
        </NavigationContext>
      </BotActivityContext>
    </MotionConfig>
  )
}
