export function isTaskRequest(text: string) {
  if (
    /[?？@]|不要|不用|别|停|取消|只分析|讨论|方案|假如|如果|稍后|重试|重新|再来|\b(?:no|not|stop|cancel|retry|plan|discuss|if)\b/iu.test(
      text,
    )
  )
    return false
  return /^(?:请|帮我|查一下|创建|执行|运行|整理|生成|please\b|run\b|create\b|write\b|check\b)/iu.test(text)
}
