import { describe, expect, it } from 'vitest'
import { appSettingsTools, settingsPlaces } from '../convex/coachAppSettings'

const registry = [
  { id: 'weightUnit', title: 'Weight unit', location: 'Settings › Preferences › Weight unit', type: 'choice' },
  { id: 'exportData', title: 'Export data', location: 'Settings › Your data › Export data', type: 'action', summary: 'CSV or JSON' },
]

describe('settings registry from the app', () => {
  it('keeps well-formed places and drops the rest', () => {
    const places = settingsPlaces([...registry, { id: 'bad id!', title: 'x', location: 'y', type: 'page' }, null, 'text', registry[0]])
    expect(places.map((place) => place.id)).toEqual(['weightUnit', 'exportData'])
    expect(settingsPlaces({ not: 'an array' })).toEqual([])
  })

  it('lists places and opens only a known one', async () => {
    const tools = appSettingsTools(JSON.stringify({ appSettings: { weightUnit: 'lb' }, settingsRegistry: registry }))
    expect(tools.tools.map((tool) => tool.function.name)).toContain('sgym_open_setting')
    const listed = await tools.handlers.sgym_get_app_settings() as { places?: unknown[] }
    expect(listed.places).toHaveLength(2)
    await expect(tools.handlers.sgym_open_setting({ id: 'delete' })).rejects.toThrow()
    await expect(tools.handlers.sgym_open_setting({ id: 'exportData' })).resolves.toMatchObject({ status: 'shown' })
    expect(tools.openedSetting()).toBe('exportData')
  })

  it('offers no open tool to clients that send no registry', () => {
    const tools = appSettingsTools(JSON.stringify({ weightUnit: 'lb' }))
    expect(tools.tools.map((tool) => tool.function.name)).not.toContain('sgym_open_setting')
  })
})
