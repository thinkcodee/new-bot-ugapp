import { Language, languageOf } from '../shared/language'
import { readStored, writeStored } from './ui/persistentStorage'

const KEY = 'language'

export function browserLanguage(): Language {
  try {
    return Language.catch(languageOf(navigator.language)).parse(readStored(KEY))
  } catch {
    return languageOf(navigator.language) // storage blocked: the browser's
  }
}

export function saveBrowserLanguage(language: Language) {
  writeStored(KEY, language)
}
