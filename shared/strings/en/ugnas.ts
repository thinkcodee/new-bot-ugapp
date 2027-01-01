import { APP_NAME } from '../../appIdentity'
import type { Strings } from '../../strings'

export const ugnas: Strings['ugnas'] = {
  login: {
    hint: 'Enter the access password to continue',
    password: 'Access password',
    wrongPassword: 'Incorrect password',
    tooManyAttempts: 'Too many attempts, please try again later',
    unreachable: 'Unable to reach the server',
    submit: 'Unlock',
    submitting: 'Signing in…',
    settingsHint: `Password can be changed in App Center → Settings for ${APP_NAME}`,
  },
  setupNotice: {
    title: `Welcome to ${APP_NAME} for UGOS`,
    body: 'Open this app once from a desktop browser to connect a model service and finish setup, then return here to start chatting.',
    retry: 'Done, reload',
  },
  webSettings: {
    title: 'Web Browser Access',
    loading: 'Loading…',
    browserSection: 'Browser access',
    webEnabled: 'Enable web browser access',
    webEnabledHint:
      'Off by default. When on, a phone or another device can open NewBot directly in a browser (the access password is required); turning it off closes that entry right away.',
    enabled: 'Enabled',
    disabled: 'Disabled',
    enabledNotice: 'Web browser access is on.',
    disabledNotice: 'Web browser access is off.',
    webPort: 'Service port',
    webPortHint:
      'The port used for direct browser access. Leave it empty to let the system assign one, or type a port between 1 and 65535 to avoid a clash with another service.',
    autoPort: 'Auto',
    applyPort: 'Apply port',
    portInUse: 'That port is already in use. Please pick another one.',
    noPort: 'No port is available. Please specify a custom port.',
    webUrl: 'Access URL',
    webUrlHint: 'Open this address in a browser on a phone or another device (the access password is required).',
    addresses: 'LAN addresses',
    addressesHint: 'Other devices on the same network can reach NewBot with these addresses.',
    noAddress: 'No LAN address detected',
    password: 'Access password',
    passwordHint:
      'Only needed when opening NewBot in a browser; the UGOS desktop window is authenticated by the system.',
    passwordValue: 'Set or change it in App Center → Settings',
    gatewayUrl: 'Gateway URL',
    gatewayUrlHint: 'The access port assigned by the UGOS gateway (the same entry as the desktop window).',
    workspaceSection: 'Workspace and mounted folders',
    workspaceCurrent: 'Current workspace',
    workspaceCurrentHint: 'The folder the bots read and write files in.',
    mountedDirs: 'Authorized folders',
    mountedDirsHint:
      'Shown after you authorize a personal or shared folder in App Center → Settings → folder access. Pick one as the workspace.',
    noMounts: 'No folder authorized yet',
    use: 'Use as workspace',
    current: 'In use',
    resetDefault: 'Restore default folder',
    restartHint: 'Saved. It takes effect after the app restarts.',
    sharedDir: 'Mount root',
    sharedDirHint: 'Folders the user authorizes are symlinked here, and the app can read and write them.',
  },
}
