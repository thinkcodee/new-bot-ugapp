import { z } from 'zod'

export const PANEL_TABS = ['feed', 'abilities', 'custom', 'library'] as const
export const PanelTab = z.enum(PANEL_TABS).catch(({ input }) => (input === 'miniApps' ? 'library' : 'feed'))
export type PanelTab = z.infer<typeof PanelTab>
