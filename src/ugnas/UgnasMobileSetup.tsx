import { type ReactNode, useState } from 'react'
import { BOT_NAME_MAX, MAIN_BOT, secretary } from '../../shared/bot'
import { ADDRESS_MAX, type AppBridge, type OnboardingChoices } from '../../shared/bridge'
import { type AccountInput, type ModelServicesView, SERVICES, type ServiceId } from '../../shared/modelServices'
import { strings } from '../../shared/strings'
import { ipcErrorMessage } from '../ipcErrorMessage'
import { IDENTITIES, suggestionsFor } from '../onboarding/identities'
import { createBot, INITIAL_SIDEBAR, renameBot, togglePin } from '../sidebar/sidebarState'
import { ServiceLogo } from '../settings/ModelLogo'
import { Button, PrimaryButton } from '../ui/Button'
import { TextInput } from '../ui/TextInput'
import { useReadOnMount } from '../ui/useReadOnMount'

const words = strings().ugnas.mobileSetup

type Step = 'model' | 'name' | 'identity'

interface Props {
  bridge: Pick<
    AppBridge,
    'getModelServices' | 'saveAccount' | 'listModels' | 'setChatModel' | 'onboard' | 'getSidebar' | 'saveSidebar'
  >
  onDone: () => void
}

/** 手机端原生窗口里的欢迎引导：连上模型服务，给助手团队起名，然后开始聊天。 */
export function UgnasMobileSetup({ bridge, onDone }: Props) {
  const [services, setServices] = useState<ModelServicesView | null>(null)
  const [readError, setReadError] = useState('')
  const [step, setStep] = useState<Step>('model')
  const [name, setName] = useState('')
  const [address, setAddress] = useState('')

  useReadOnMount(
    () => bridge.getModelServices(),
    setServices,
    (cause) => setReadError(ipcErrorMessage(cause)),
  )

  if (step === 'model')
    return (
      <ModelStep
        bridge={bridge}
        services={services}
        readError={readError}
        onServicesChange={setServices}
        onNext={() => setStep('name')}
      />
    )
  if (step === 'name')
    return (
      <NameStep
        name={name}
        address={address}
        onName={setName}
        onAddress={setAddress}
        onBack={() => setStep('model')}
        onNext={() => setStep('identity')}
      />
    )
  return (
    <IdentityStep
      bridge={bridge}
      bossName={name.trim() || MAIN_BOT.name}
      address={address.trim()}
      onBack={() => setStep('name')}
      onDone={onDone}
    />
  )
}

interface ModelStepProps {
  bridge: Props['bridge']
  services: ModelServicesView | null
  readError: string
  onServicesChange: (services: ModelServicesView) => void
  onNext: () => void
}

/** 第一步：挑一个模型服务，填 API Key，连上后挑一个对话模型。 */
function ModelStep({ bridge, services, readError, onServicesChange, onNext }: ModelStepProps) {
  const [serviceId, setServiceId] = useState<ServiceId>('deepseek')
  const [apiKey, setApiKey] = useState('')
  const [baseURL, setBaseURL] = useState('')
  const [models, setModels] = useState<string[]>([])
  const [model, setModel] = useState('')
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const service = SERVICES[serviceId]
  const isCustom = service.kind === 'custom'

  const connect = async () => {
    setBusy(true)
    setError('')
    try {
      const input: AccountInput = {
        id: null,
        service: serviceId,
        name: isCustom ? hostOf(baseURL) : '',
        baseURL: isCustom ? baseURL : service.baseURL,
        apiKey: apiKey.trim(),
      }
      const result = await bridge.saveAccount(input, 'chat')
      if ('kind' in result) {
        setError(words.failed)
        return
      }
      onServicesChange(result)
      const accountId = result.chat?.accountId ?? ''
      const listed = await bridge.listModels(accountId)
      setModels(listed)
      setModel(result.chat?.model ?? listed[0] ?? '')
    } catch (cause) {
      setError(ipcErrorMessage(cause))
    } finally {
      setBusy(false)
    }
  }

  const pickModel = async () => {
    const accountId = services?.chat?.accountId
    const current = services?.chat?.model
    if (!accountId || !current) return
    setBusy(true)
    setError('')
    try {
      onServicesChange(await bridge.setChatModel({ accountId, model: model || current }))
      onNext()
    } catch (cause) {
      setError(ipcErrorMessage(cause))
    } finally {
      setBusy(false)
    }
  }

  const connected = services?.chat
  const account = services?.accounts.find((candidate) => candidate.id === connected?.accountId)
  const needsKey = service.kind === 'key' && !apiKey.trim()
  const chosenModel = model || connected?.model || ''

  return (
    <Screen title={words.modelTitle} lede={words.modelLede}>
      {readError && <Notice>{readError}</Notice>}
      {connected ? (
        <>
          <Field label={words.modelTitle} id="ugnas-mobile-model">
            <div className="flex items-center gap-2.5">
              <ServiceLogo service={account?.service ?? 'deepseek'} name={account?.name ?? ''} size={28} />
              <span className="min-w-0 flex-1 truncate font-mono text-sm">{chosenModel}</span>
            </div>
          </Field>
          {models.length > 0 && (
            <Field label={words.pickModel} id="ugnas-mobile-pick-model">
              <select
                id="ugnas-mobile-pick-model"
                value={chosenModel}
                onChange={(event) => setModel(event.target.value)}
                className="h-10 w-full rounded-md border border-line bg-surface px-3 font-mono text-sm"
              >
                {models.map((name) => (
                  <option key={name} value={name}>
                    {name}
                  </option>
                ))}
              </select>
            </Field>
          )}
          {error && <Notice>{error}</Notice>}
          <Footer>
            <PrimaryButton disabled={busy || !chosenModel} onClick={() => void pickModel()}>
              {busy ? words.saving : words.next}
            </PrimaryButton>
          </Footer>
        </>
      ) : (
        <>
          <Field label={words.modelTitle} id="ugnas-mobile-service">
            <select
              id="ugnas-mobile-service"
              value={serviceId}
              onChange={(event) => {
                const picked = Object.values(SERVICES).find((candidate) => candidate.id === event.target.value)
                if (picked) setServiceId(picked.id)
              }}
              className="h-10 w-full rounded-md border border-line bg-surface px-3 text-sm"
            >
              {Object.values(SERVICES)
                .filter((candidate) => candidate.kind !== 'custom')
                .map((candidate) => (
                  <option key={candidate.id} value={candidate.id}>
                    {candidate.name}
                  </option>
                ))}
            </select>
          </Field>
          {isCustom && (
            <Field label={strings().models.account.address} id="ugnas-mobile-address">
              <TextInput
                id="ugnas-mobile-address"
                value={baseURL}
                onChange={(event) => setBaseURL(event.target.value)}
                placeholder="https://…/v1"
                autoComplete="off"
                inputMode="url"
                className="h-10 w-full rounded-md px-3 font-mono"
              />
            </Field>
          )}
          <Field label={strings().models.account.apiKey} id="ugnas-mobile-key">
            <TextInput
              id="ugnas-mobile-key"
              type="password"
              value={apiKey}
              onChange={(event) => setApiKey(event.target.value)}
              placeholder={strings().models.account.pasteKey}
              autoComplete="off"
              className="h-10 w-full rounded-md px-3 font-mono"
            />
          </Field>
          {error && <Notice>{error}</Notice>}
          <Footer>
            <PrimaryButton disabled={busy || needsKey || (isCustom && !baseURL.trim())} onClick={() => void connect()}>
              {busy ? words.connecting : words.connect}
            </PrimaryButton>
          </Footer>
        </>
      )}
    </Screen>
  )
}

interface NameStepProps {
  name: string
  address: string
  onName: (name: string) => void
  onAddress: (address: string) => void
  onBack: () => void
  onNext: () => void
}

/** 第二步：给主助手起名，并告诉它怎么称呼你。 */
function NameStep({ name, address, onName, onAddress, onBack, onNext }: NameStepProps) {
  return (
    <Screen title={words.connectTitle} lede={words.connectLede}>
      <Field label={words.nameLabel} id="ugnas-mobile-name">
        <TextInput
          id="ugnas-mobile-name"
          value={name}
          onChange={(event) => onName(event.target.value)}
          placeholder={words.namePlaceholder}
          maxLength={BOT_NAME_MAX}
          autoComplete="off"
          className="h-11 w-full rounded-lg px-3.5"
        />
      </Field>
      <Field label={words.addressLabel} id="ugnas-mobile-address-name">
        <TextInput
          id="ugnas-mobile-address-name"
          value={address}
          onChange={(event) => onAddress(event.target.value)}
          placeholder={words.addressPlaceholder}
          maxLength={ADDRESS_MAX}
          autoComplete="off"
          className="h-11 w-full rounded-lg px-3.5"
        />
      </Field>
      <Footer>
        <Button onClick={onBack}>{words.back}</Button>
        <PrimaryButton onClick={onNext}>{words.next}</PrimaryButton>
      </Footer>
    </Screen>
  )
}

interface IdentityStepProps {
  bridge: Props['bridge']
  bossName: string
  address: string
  onBack: () => void
  onDone: () => void
}

/** 第三步：挑一个团队（不挑也能用），然后完成引导。 */
function IdentityStep({ bridge, bossName, address, onBack, onDone }: IdentityStepProps) {
  const [identityId, setIdentityId] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')

  const hire = async (withTeam: boolean) => {
    setBusy(true)
    setError('')
    try {
      const identity = IDENTITIES.find((candidate) => candidate.id === identityId)
      const choices: OnboardingChoices = {
        bossName,
        address,
        hires: withTeam && identity ? identity.hires.map(({ id: _crewId, ...look }) => look) : [],
        suggestions: withTeam ? suggestionsFor(identity ?? null) : [],
      }
      const bots = await bridge.onboard(choices)
      const saved = (await bridge.getSidebar()) ?? INITIAL_SIDEBAR
      let next = renameBot(saved, MAIN_BOT.id, bossName)
      for (const bot of bots) next = createBot(next, bot)
      next = togglePin(next, secretary().id)
      await bridge.saveSidebar(next)
      onDone()
    } catch (cause) {
      setError(ipcErrorMessage(cause))
      setBusy(false)
    }
  }

  return (
    <Screen title={words.identityTitle} lede={words.identityLede}>
      <div className="flex flex-wrap gap-2">
        {IDENTITIES.map((identity) => (
          <button
            key={identity.id}
            type="button"
            aria-pressed={identity.id === identityId}
            onClick={() => setIdentityId(identity.id)}
            className="h-9 rounded-full bg-surface px-4 text-md shadow-card aria-pressed:bg-ink aria-pressed:text-canvas aria-pressed:shadow-none"
          >
            {identity.label}
          </button>
        ))}
      </div>
      {error && <Notice>{error}</Notice>}
      <Footer>
        <Button onClick={onBack} disabled={busy}>
          {words.back}
        </Button>
        <Button onClick={() => void hire(false)} disabled={busy}>
          {words.skipTeam}
        </Button>
        <PrimaryButton onClick={() => void hire(true)} disabled={busy || !identityId}>
          {busy ? words.hiring : words.done}
        </PrimaryButton>
      </Footer>
    </Screen>
  )
}

const hostOf = (address: string) => address.replace(/^https?:\/\//, '').split('/')[0] ?? address

/** 引导页的一屏：标题、说明、内容。 */
function Screen({ title, lede, children }: { title: string; lede: string; children: ReactNode }) {
  return (
    <main className="flex h-dvh flex-col overflow-y-auto bg-canvas px-5 pt-[max(2rem,env(safe-area-inset-top))] pb-[max(1.5rem,env(safe-area-inset-bottom))]">
      <h1 className="text-xl font-semibold tracking-tight">{title}</h1>
      <p className="mt-1.5 text-sm text-soft">{lede}</p>
      <div className="mt-6 flex flex-1 flex-col gap-4">{children}</div>
    </main>
  )
}

function Field({ label, id, children }: { label: string; id: string; children: ReactNode }) {
  return (
    <div className="flex flex-col gap-1.5">
      <label htmlFor={id} className="text-sm text-soft">
        {label}
      </label>
      {children}
    </div>
  )
}

function Notice({ children }: { children: ReactNode }) {
  return (
    <p role="alert" className="text-sm text-danger">
      {children}
    </p>
  )
}

function Footer({ children }: { children: ReactNode }) {
  return <div className="mt-auto flex flex-wrap items-center justify-end gap-2 pt-4">{children}</div>
}
