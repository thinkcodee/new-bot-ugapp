import { MODEL_PROTOCOLS, ModelProtocol } from '../shared/modelServices'
import { strings } from '../shared/strings'
import { MenuField } from './ui/MenuField'

interface Props {
  value: ModelProtocol
  onChange: (protocol: ModelProtocol) => void
  disabled?: boolean
}

export function ProtocolField({ value, onChange, disabled }: Props) {
  return (
    <MenuField
      label={strings().models.account.protocol}
      value={MODEL_PROTOCOLS[value].name}
      disabled={disabled}
      items={ModelProtocol.options.map((protocol) => ({
        label: MODEL_PROTOCOLS[protocol].name,
        detail: MODEL_PROTOCOLS[protocol].path,
        checked: protocol === value,
        onSelect: () => onChange(protocol),
      }))}
    />
  )
}
