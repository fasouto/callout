// Every call on `$` is in this file so that `claude plugin validate` sees them.

import type { EngineInterface, Register, Timer } from 'claude-code'
import {
  CLAIM_LIFETIME_MS,
  READY_WAIT_MS,
  STORE_KEY,
  USAGE,
  type Outcome,
  type PendingReview,
  aliveArgv,
  baseName,
  claimArgv,
  deliveryFor,
  fileIn,
  findFilePrompt,
  isPendingReview,
  launchArgv,
  launchFolder,
  launchRoot,
  openingText,
  outcomeOf,
  overflowFile,
  parseCalloutArgs,
  removeArgv,
  replySubject,
  reviewIdIn,
  toolResultText,
  waitArgv,
  withoutStale,
} from './reviews'

const COMMAND = 'callout'

const TOOL = {
  name: 'review_document',
  description: [
    'Opens a finished document in the Callout app, where the user marks it up by hand (strikes out, replaces, inserts, comments) before it goes out.',
    'Use it right after writing or substantially rewriting a document the user will send to someone else: a CV, a cover letter, a proposal, a blog post, a long email or message. Also when the user asks to review, annotate or mark up a document, and when they ask to open or edit any text or Markdown file (an article, notes) in Callout, whoever wrote it.',
    'Not for code, plans, short answers or chat replies.',
    'When the user edits the text in place, the plugin saves the file itself and leaves a note saying so, so re-read the file before you change it.',
    'Open the PDF when you generated one (it is what the reader will see), otherwise the source file itself (Markdown, HTML, plain text). Feedback is always applied to the source, never to a PDF.',
    'The call returns as soon as the document is open. End your turn then: the user\'s feedback arrives later as a message from the callout plugin that starts with "Callout:". Do not open another review after applying feedback unless the user asks for one.',
  ].join(' '),
  inputSchema: {
    type: 'object',
    properties: {
      path: { type: 'string', description: 'Absolute path of the finished file: Markdown, plain text, HTML or PDF.' },
      title: { type: 'string', description: 'What the review window calls the document; the file name when left out.' },
    },
    required: ['path'],
  },
  isDeferred: false,
} as const

const ENGINE_EVENT_KEYS = new Set(['tool', 'tool_use_id', 'agentId', 'consent'])
const ALIVE_CHECK_MS = 30_000
const LAUNCH_TIMEOUT_MS = 15_000

let toolName: string | undefined
let shim: string | undefined
let tick: Timer | undefined
let polling = false
const aliveCheckedAt = new Map<string, number>()

export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    const started = await next(e)
    if (!e.isInteractive || !(await $.fs.exists('/bin/sh'))) return started
    shim = `${$.plugin.root}/bin/callout`
    await $.command.register({
      name: COMMAND,
      description: "Open Claude's last reply in Callout to mark it up. A number opens an earlier reply, and a file path, or words describing a file, open that file.",
      argumentHint: '[replies back | file | which file]',
    })
    toolName = (await $.tool.register(TOOL)).tool
    // Not awaited here: delivering submits a prompt, which waits for the session this hook is starting.
    startTick($)
    return started
  })

  on('session.end', ($, e, next) => {
    stopTick()
    return next(e)
  })

  on('command.run', { command: COMMAND }, async ($, e) => {
    const cwd = await $.session.cwd()
    const parsed = parseCalloutArgs(e.args, cwd, await $.env.get('HOME'))
    if (parsed === undefined) return { text: USAGE }
    if (parsed.kind === 'file') {
      if (!(await isFile($, parsed.path))) {
        const text = findFilePrompt(e.args.trim(), cwd)
        // Submitted once the command has run: from inside its hook the engine refuses, as the prompt would wait on that hook.
        $.clock.after(1, () => void $.prompt.submit({ text }))
        return {}
      }
      const opened = await openDocument($, parsed.path)
      return { text: opened.ok ? openingText(opened.review) : opened.message }
    }
    const session = await $.session.id()
    const opened = await open($, { session, kind: 'reply', subject: replySubject(parsed.back) }, [
      'last-reply',
      String(parsed.back),
      '--session',
      session,
      '--json',
    ])
    return { text: opened.ok ? openingText(opened.review) : opened.message }
  }).catch(($, e, next) => ({ text: `Callout could not start the review: ${next.error.message ?? next.error.kind}.` }))

  // Served once the call is allowed: at tool.call, ahead of the permission check, the engine refuses the tool's $.process.run.
  on('tool.run', async ($, e, next) => {
    if (toolName === undefined || e.tool !== toolName) return next(e)
    if (e.agentId !== undefined) return { deny: 'Callout reviews are opened from the main conversation only, not from a subagent.' }
    const args = Object.fromEntries(Object.entries(e).filter(([key]) => !ENGINE_EVENT_KEYS.has(key)))
    const path = typeof args.path === 'string' ? args.path : ''
    const title = typeof args.title === 'string' && args.title.trim() !== '' ? args.title.trim() : undefined
    if (!path.startsWith('/')) return { deny: `review_document takes the absolute path of the finished file; ${JSON.stringify(path)} is not one.` }
    const opened = await openDocument($, path, title)
    return opened.ok ? { result: toolResultText(opened.review), isEnd: true } : { deny: opened.message }
  }).catch(($, e, next) => (next.called ? next(e) : { deny: `Callout could not start the review: ${next.error.message ?? next.error.kind}.` }))
}

type Opened = { ok: true; review: PendingReview } | { ok: false; message: string }

async function isFile($: EngineInterface, path: string): Promise<boolean> {
  return (await $.fs.exists(path)) && (await $.fs.stat(path)).kind !== 'dir'
}

async function openDocument($: EngineInterface, path: string, title?: string): Promise<Opened> {
  if (!(await $.fs.exists(path))) return { ok: false, message: `There is no file at ${path}.` }
  const { kind, version } = await $.fs.stat(path)
  if (kind === 'dir') return { ok: false, message: `${path} is a folder. Give a file to open.` }
  // Kept so that, if the file changes while the review is open, Claude can tell the user's edits from the newer changes.
  const text = path.toLowerCase().endsWith('.pdf') ? undefined : await $.fs.read(path).catch(() => undefined)
  const session = await $.session.id()
  const opened = await open($, { session, kind: 'document', subject: title ?? baseName(path), path, ...(version === undefined ? {} : { version }) }, [
    'review',
    path,
    '--session',
    session,
    '--json',
    ...(title === undefined ? [] : ['--title', title]),
  ])
  if (opened.ok && text !== undefined) await $.fs.write(fileIn(opened.review.folder, 'opened'), text)
  return opened
}

async function open($: EngineInterface, review: Omit<PendingReview, 'folder' | 'startedAt'>, toolArgs: readonly string[]): Promise<Opened> {
  const home = await $.env.get('HOME')
  if (home === undefined || shim === undefined) return { ok: false, message: 'Callout could not start the review: HOME is not set.' }
  const now = await $.clock.now()
  const folder = launchFolder(launchRoot(home), review.session, now, Math.random().toString(36).slice(2, 10))
  const record: PendingReview = { ...review, folder, startedAt: now }

  const all = await pendingReviews($)
  const kept = withoutStale(all, now)
  await $.store.set(STORE_KEY, [...kept, record])
  for (const stale of all.filter(r => !kept.includes(r))) await $.process.run(removeArgv(stale.folder))

  const launched = await $.process.run(launchArgv(folder, [shim, ...toolArgs]), { timeoutMs: LAUNCH_TIMEOUT_MS })
  if (launched.exitCode !== 0) {
    await forget($, record)
    return { ok: false, message: `Callout could not start the review: ${launched.stderr.trim() || `the launcher exited with status ${launched.exitCode}`}.` }
  }
  await $.process.run(waitArgv(folder, READY_WAIT_MS), { timeoutMs: READY_WAIT_MS + LAUNCH_TIMEOUT_MS })

  const output = await readOutput($, folder)
  if (output.exitCode !== undefined) {
    const outcome = outcomeOf(output.stdout, output.stderr, output.exitCode)
    if (outcome.kind === 'silent') {
      await forget($, record)
      await $.process.run(removeArgv(folder))
      return { ok: false, message: outcome.reason }
    }
  }
  const opened = await noteId($, record, output.stderr)
  startTick($)
  return { ok: true, review: opened }
}

async function readOutput($: EngineInterface, folder: string): Promise<{ stdout: string; stderr: string; exitCode: number | undefined }> {
  const exit = await readIfExists($, fileIn(folder, 'exit'))
  return {
    stdout: await readIfExists($, fileIn(folder, 'stdout')),
    stderr: await readIfExists($, fileIn(folder, 'stderr')),
    exitCode: exit.trim() === '' ? undefined : Number(exit.trim()),
  }
}

async function readIfExists($: EngineInterface, path: string): Promise<string> {
  return (await $.fs.exists(path)) ? $.fs.read(path) : ''
}

async function noteId($: EngineInterface, review: PendingReview, stderr: string): Promise<PendingReview> {
  const id = review.id ?? reviewIdIn(stderr)
  if (id === undefined || id === review.id) return review
  const named = { ...review, id }
  await updateReviews($, all => all.map(r => (r.folder === review.folder ? named : r)))
  return named
}

async function pendingReviews($: EngineInterface): Promise<PendingReview[]> {
  const stored = await $.store.get(STORE_KEY)
  return Array.isArray(stored) ? stored.filter(isPendingReview) : []
}

// The store is one file shared by every Claude Code process, so a write starts from a fresh read.
async function updateReviews($: EngineInterface, change: (all: PendingReview[]) => PendingReview[]): Promise<void> {
  await $.store.set(STORE_KEY, change(await pendingReviews($)))
}

async function forget($: EngineInterface, review: PendingReview): Promise<void> {
  await updateReviews($, all => all.filter(r => r.folder !== review.folder))
}

function startTick($: EngineInterface): void {
  tick ??= $.clock.every(1000, () => void poll($))
}

function stopTick(): void {
  tick?.cancel()
  tick = undefined
}

async function poll($: EngineInterface): Promise<void> {
  if (polling) return
  polling = true
  try {
    // Read on every pass: a /clear changes the id with no session.start.
    const session = await $.session.id()
    const mine = (await pendingReviews($)).filter(r => r.session === session)
    if (mine.length === 0) return stopTick()
    startTick($)
    for (const review of mine) await settle($, review)
  } finally {
    polling = false
  }
}

async function settle($: EngineInterface, pending: PendingReview): Promise<void> {
  const { folder } = pending
  if (!(await $.fs.exists(folder))) return forget($, pending)
  if (await $.fs.exists(fileIn(folder, 'settled'))) return claimedAlready($, pending)
  const review = await noteId($, pending, await readIfExists($, fileIn(folder, 'stderr')))
  const finished = (await $.fs.exists(fileIn(folder, 'exit'))) || (await stoppedWithoutResult($, review))
  if (!finished) return
  if ((await $.process.run(claimArgv(folder))).exitCode !== 0) return

  const output = await readOutput($, folder)
  const parsed = outcomeOf(output.stdout, output.stderr, output.exitCode)
  const outcome = await save($, review, parsed)
  const file = overflowFile(review, outcome)
  if (file !== undefined && outcome.kind === 'edited') await $.fs.write(file, outcome.text)
  const delivery = deliveryFor(review, outcome)
  if ('submit' in delivery) await $.prompt.submit({ text: delivery.submit })
  else {
    if ('note' in delivery) await $.session.append({ message: { type: 'user', content: [{ type: 'text', text: delivery.note }] } })
    $.ui.log(delivery.log)
  }
  await $.fs.write(fileIn(folder, 'delivered'), '')
  await forget($, review)
  const keepFolder = file !== undefined || (outcome.kind === 'edited' && outcome.opened !== undefined)
  if (!keepFolder) await $.process.run(removeArgv(folder))
}

// A stale version is a miss, not an error: the file changed while the review was open, so Claude merges instead.
async function save($: EngineInterface, review: PendingReview, outcome: Outcome): Promise<Outcome> {
  if (outcome.kind !== 'edited' || review.kind !== 'document' || review.path === undefined || review.version === undefined) return outcome
  try {
    const written = await $.fs.write(review.path, outcome.text, { ifVersion: review.version })
    if (written.isSet) return { kind: 'saved' }
    const opened = fileIn(review.folder, 'opened')
    return { ...outcome, conflict: true, ...((await $.fs.exists(opened)) ? { opened } : {}) }
  } catch {
    return outcome
  }
}

async function claimedAlready($: EngineInterface, review: PendingReview): Promise<void> {
  if (await $.fs.exists(fileIn(review.folder, 'delivered'))) return forget($, review)
  const claimed = await $.fs.stat(fileIn(review.folder, 'settled'))
  if ((await $.clock.now()) - claimed.mtimeMs < CLAIM_LIFETIME_MS) return
  const recover = review.id === undefined ? '' : `; \`callout result ${review.id}\` prints it`
  $.ui.log(`${review.subject} finished, but its result was not delivered${recover}.`)
  await forget($, review)
  await $.process.run(removeArgv(review.folder))
}

async function stoppedWithoutResult($: EngineInterface, review: PendingReview): Promise<boolean> {
  const now = await $.clock.now()
  const checkedAt = aliveCheckedAt.get(review.folder) ?? review.startedAt
  if (now - checkedAt < ALIVE_CHECK_MS) return false
  aliveCheckedAt.set(review.folder, now)
  return (await $.process.run(aliveArgv(review.folder))).exitCode !== 0
}
