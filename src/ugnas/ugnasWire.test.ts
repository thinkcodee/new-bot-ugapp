import { expect, it } from 'vitest'
import { BYTES_KEY, UNDEFINED_KEY } from '../../shared/ugnasProtocol'
import { encodeArguments } from './ugnasWire'

it('keeps an optional argument undefined instead of letting JSON turn it into null', () => {
  expect(JSON.stringify(['chief', undefined], encodeArguments)).toBe(
    JSON.stringify(['chief', { [UNDEFINED_KEY]: true }]),
  )
})

it('leaves a real null alone so nullable bridge methods still see null', () => {
  expect(JSON.stringify(['chief', null], encodeArguments)).toBe('["chief",null]')
})

it('still omits an object property that is undefined instead of marking it', () => {
  expect(JSON.stringify([{ a: 1, b: undefined }], encodeArguments)).toBe('[{"a":1}]')
})

it('marks a gap in a nested array too so the backend can put it back', () => {
  expect(JSON.stringify([['a', undefined]], encodeArguments)).toBe(JSON.stringify([['a', { [UNDEFINED_KEY]: true }]]))
})

it('still encodes attachment bytes alongside the undefined marker', () => {
  const payload = JSON.stringify(['chief', undefined, new Uint8Array([1, 2, 3])], encodeArguments)
  expect(JSON.parse(payload)).toEqual(['chief', { [UNDEFINED_KEY]: true }, { [BYTES_KEY]: btoa('\x01\x02\x03') }])
})
