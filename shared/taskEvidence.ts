import { z } from 'zod'
import { GitHubRelease } from './collaboration'

export const TASK_EVIDENCE_MAX_ITEMS = 20

const GitHub = z
  .strictObject({
    repository: GitHubRelease.shape.repository,
    pullNumber: z.number().int().positive().optional(),
    headSha: z
      .string()
      .regex(/^[a-fA-F0-9]{7,40}$/)
      .optional(),
    workflow: z
      .string()
      .regex(/^[\w.\x2d]{1,120}\.ya?ml$/)
      .optional(),
    branch: z.string().trim().min(1).max(255).optional(),
    tag: GitHubRelease.shape.tag.optional(),
  })
  .refine(({ pullNumber, workflow, tag }) => Boolean(pullNumber || workflow || tag))

export const TaskEvidence = z
  .strictObject({
    files: z.array(z.string().trim().min(1).max(1024)).min(1).max(TASK_EVIDENCE_MAX_ITEMS).optional(),
    tools: z
      .array(
        z
          .string()
          .regex(/^[\w\x2d]{1,64}$/)
          .refine((name) => name !== 'set_status'),
      )
      .min(1)
      .max(TASK_EVIDENCE_MAX_ITEMS)
      .optional(),
    github: GitHub.optional(),
  })
  .refine(({ files, tools, github }) => Boolean(files || tools || github))
export type TaskEvidence = z.infer<typeof TaskEvidence>
