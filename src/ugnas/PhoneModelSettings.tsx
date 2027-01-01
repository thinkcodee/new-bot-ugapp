import { type ModelServicesView } from '../../shared/modelServices'
import { strings } from '../../shared/strings'
import { ModelSettings } from '../settings/ModelSettings'
import { Dialog } from '../ui/Dialog'
import { IconButton } from '../ui/IconButton'
import type { AppBridge } from '../../shared/bridge'

interface Props {
  bridge: Pick<
    AppBridge,
    | 'listModels'
    | 'setChatModel'
    | 'setSearchProvider'
    | 'saveTavily'
    | 'removeTavily'
    | 'saveAccount'
    | 'previewAccount'
    | 'testAccount'
    | 'removeAccount'
  >
  services: ModelServicesView
  onServicesChange: (services: ModelServicesView) => void
  onClose: () => void
}

/** 手机端的「模型服务」设置：配置 API Key 与主模型，不必去电脑上。 */
export function PhoneModelSettings({ bridge, services, onServicesChange, onClose }: Props) {
  return (
    <Dialog
      labelledBy="phone-model-title"
      onClose={onClose}
      className="mx-0 mt-auto mb-0 flex h-[88dvh] max-h-none w-full max-w-none flex-col overflow-hidden rounded-t-2xl bg-canvas"
    >
      <div className="flex items-center gap-2 px-4 pt-3">
        <h2 id="phone-model-title" className="min-w-0 flex-1 text-lg font-semibold">
          {strings().ugnas.mobileSetup.settingsTitle}
        </h2>
        <IconButton icon="close" label={strings().ui.close} onClick={onClose} />
      </div>
      <div className="min-h-0 flex-1 overflow-y-auto">
        <ModelSettings bridge={bridge} services={services} onServicesChange={onServicesChange} />
      </div>
    </Dialog>
  )
}
