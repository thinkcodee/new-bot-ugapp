import crypto from 'node:crypto'
import fs from 'node:fs'
import path from 'node:path'

const HOME = process.env.UGAPP_DATA_DIR || '/appdata'
const key = fs.readFileSync(path.join(HOME, '.credential.key'))

/** 与 ugnas/backend/electron-shim.ts 的 safeStorage 一致。 */
function encryptString(plain) {
  const iv = crypto.randomBytes(12)
  const cipher = crypto.createCipheriv('aes-256-gcm', key, iv)
  const encrypted = Buffer.concat([cipher.update(plain, 'utf8'), cipher.final()])
  const packed = Buffer.concat([iv, cipher.getAuthTag(), encrypted]).toString('base64')
  return Buffer.concat([Buffer.from('v1:'), Buffer.from(packed, 'utf8')])
}

function decryptString(buffer) {
  const raw = buffer.toString('utf8')
  const packed = Buffer.from(raw.slice(3), 'base64')
  const decipher = crypto.createDecipheriv('aes-256-gcm', key, packed.subarray(0, 12))
  decipher.setAuthTag(packed.subarray(12, 28))
  return Buffer.concat([decipher.update(packed.subarray(28)), decipher.final()]).toString('utf8')
}

const value = JSON.stringify({ accounts: [{ id: 'deepseek', apiKey: 'sk-test' }], chat: null })
const encrypted = encryptString(value)
console.log('encrypt OK, bytes:', encrypted.length, 'head:', encrypted.toString('utf8').slice(0, 12))

const target = path.join(HOME, 'model.bin')
const staged = path.join(HOME, 'model.bin.writing-test')
try {
  fs.writeFileSync(staged, encrypted, { flag: 'wx', mode: 0o600, flush: true })
  fs.renameSync(staged, target)
  console.log('写入 OK')
  console.log('读回:', decryptString(fs.readFileSync(target)).slice(0, 60))
  fs.rmSync(target, { force: true })
  console.log('清理 OK')
} catch (error) {
  console.log('FAIL:', error.code, error.message)
}
