import { act, cleanup, render, screen } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { afterEach, expect, it, vi } from 'vitest'
import { strings } from '../../shared/strings'
import { UgnasDataSettings } from './UgnasDataSettings'

const DATA_DIR = '/volume3/@appdata/com.personal.thinkcodee.newbot/data'

// vi.mock 会被提升，工厂里只能用字面量，不能引用顶层的 DATA_DIR
vi.mock('./ugnasBridge', () => ({
  ugnasInfo: async () => ({
    webEnabled: false,
    webPort: null,
    gatewayHttpPort: null,
    addresses: [],
    dataDir: '/volume3/@appdata/com.personal.thinkcodee.newbot/data',
    sharedDir: '/volume3/@appstore/com.personal.thinkcodee.newbot/shared',
    sharedEntries: ['docs'],
    workspaceRoot: '/volume3/@appdata/com.personal.thinkcodee.newbot/data/library',
    defaultWorkspaceRoot: '/volume3/@appdata/com.personal.thinkcodee.newbot/data/library',
  }),
}))

afterEach(cleanup)

const words = strings().ugnas.dataSettings

async function renderPage(onOpenWorkspace = vi.fn()) {
  await act(async () => {
    render(<UgnasDataSettings onOpenWorkspace={onOpenWorkspace} />)
  })
  return onOpenWorkspace
}

it('shows the NAS-managed data directory without a missing-handler error', async () => {
  await renderPage()
  expect(screen.getByText(DATA_DIR)).toBeTruthy()
  expect(screen.getByText(words.dataDirHint)).toBeTruthy()
  expect(screen.queryByText(/not available on UGOS/)).toBeNull()
  expect(screen.queryByRole('button', { name: strings().settings.data.change })).toBeNull()
})

it('points the user to the workspace settings page', async () => {
  const onOpenWorkspace = await renderPage()
  await userEvent.click(screen.getByRole('button', { name: words.openWorkspace }))
  expect(onOpenWorkspace).toHaveBeenCalledOnce()
})
