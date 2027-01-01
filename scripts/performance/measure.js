const switchProbe = (() => {
  if (!PerformanceObserver.supportedEntryTypes.includes('longtask')) throw new Error('Missing long task observer')
  let longTasks = 0
  const observer = new PerformanceObserver((list) => {
    longTasks += list.getEntries().length
  })
  observer.observe({ type: 'longtask' })
  const drafts = new Map()
  let sample

  function locate(id, text) {
    const button = document.querySelector(`button[data-bot="${id}"]`)
    if (!button || button.getAttribute('aria-current') === 'true') throw new Error(`No switch to ${id}`)
    button.scrollIntoView({ block: 'nearest', behavior: 'instant' })
    const rect = button.getBoundingClientRect()
    const x = rect.x + rect.width / 2
    const y = rect.y + rect.height / 2
    if (document.elementFromPoint(x, y)?.closest('button') !== button) throw new Error(`Obscured bot ${id}`)
    sample = { button, id, text }
    return { x, y }
  }

  document.addEventListener(
    'click',
    (event) => {
      const current = sample
      if (!event.isTrusted || event.target.closest('button') !== current?.button) return
      current.start = performance.now()
      const check = () => {
        if (current !== sample || performance.now() - current.start > 5000) return
        const scroll = document.querySelector('[data-chat-scroll]')
        const list = scroll?.querySelector('[data-testid=messages]')
        const tail = list?.querySelector(':scope > [data-pages] > :last-child > :last-child') ?? list?.lastElementChild
        if (
          current.button.getAttribute('aria-current') === 'true' &&
          tail?.textContent.includes(`End of chat ${current.id} done`) &&
          tail.checkVisibility({ opacityProperty: true, visibilityProperty: true }) &&
          tail.getBoundingClientRect().bottom > scroll.getBoundingClientRect().top &&
          tail.getBoundingClientRect().top < scroll.getBoundingClientRect().bottom &&
          Math.abs(scroll.scrollHeight - scroll.scrollTop - scroll.clientHeight) <= 2 &&
          Number(getComputedStyle(tail).opacity) * Number(getComputedStyle(list).opacity) >= 0.99
        ) {
          if (current.readable) {
            current.ready = performance.now() - current.start
            current.nodes = list.querySelectorAll('*').length
            return
          }
          current.readable = true
        } else current.readable = false
        requestAnimationFrame(check)
      }
      requestAnimationFrame(check)
    },
    true,
  )

  document.addEventListener(
    'input',
    (event) => {
      if (!sample?.text || !event.isTrusted || event.data !== sample.text) return
      if (
        event.target !== document.querySelector('main [role=textbox]') ||
        sample.button.getAttribute('aria-current') !== 'true'
      )
        return
      sample.input = performance.now() - sample.start
    },
    true,
  )

  function focus() {
    const editor = document.querySelector('main [role=textbox]')
    editor.focus()
    sample.editor = editor
    const before = drafts.get(sample.id) ?? ''
    if (editor.textContent !== before) throw new Error('Draft lost or restored to wrong bot')
    drafts.set(sample.id, before + sample.text)
  }

  async function read() {
    for (let attempt = 0; attempt < 100 && !sample.ready; attempt++)
      await new Promise((resolve) => setTimeout(resolve, 50))
    const { id, ready, input, nodes, editor, text, button } = sample
    if (!ready || button.getAttribute('aria-current') !== 'true') throw new Error(`Missing readable tail for ${id}`)
    if (text && (!input || !editor.isConnected || editor.textContent !== drafts.get(id)))
      throw new Error(`Input lost or sent to wrong target for ${id}`)
    return { ready, input, nodes }
  }

  async function scroll() {
    const element = document.querySelector('[data-chat-scroll]')
    const bottom = element.scrollTop
    if (bottom < 1200) throw new Error('Chat is too short to test scrolling')
    const frame = () => new Promise(requestAnimationFrame)
    const start = await frame()
    let end
    for (let index = 1; index <= 120; index++) {
      element.scrollTop = bottom - 12 * Math.min(index, 120 - index)
      end = await frame()
      if (index === 60 && element.scrollTop >= bottom - 600) throw new Error('Chat did not scroll')
    }
    return 120000 / (end - start)
  }

  return { locate, focus, read, scroll, longTasks: () => longTasks + observer.takeRecords().length }
})()
