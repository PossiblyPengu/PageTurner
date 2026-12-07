#!/usr/bin/env node
/**
 * Delete a Pages project's old deployments; run after each deploy.
 *
 * Every deployment keeps its own address (abc123.<project>.pages.dev) and runs
 * its own code against the live database and today's secrets, so an old one
 * keeps any hole a later deploy closed, for good. This keeps the newest few:
 * the live one and one to roll back to.
 *
 *   node scripts/prune-deployments.mjs <project> [keep]
 *
 * keep (default 2) applies to production and to previews alike. After a
 * security fix run it with 1, so nothing older answers. Uses wrangler's own
 * sign-in, as the deploy did. It never fails the deploy: a problem is reported
 * and the next run tries again.
 */
import { spawnSync } from 'node:child_process'

const [project, keepArg = '2'] = process.argv.slice(2)
const keep = Number(keepArg)
if (!project || !Number.isInteger(keep) || keep < 1) {
  console.error('usage: node scripts/prune-deployments.mjs <project> [keep >= 1]')
  process.exit(1)
}

const wrangler = (args) =>
  spawnSync('npx', ['wrangler', 'pages', 'deployment', ...args, '--project-name', project], {
    encoding: 'utf8',
    shell: process.platform === 'win32',
  })

let deleted = 0
let failed = 0
for (const environment of ['production', 'preview']) {
  const list = wrangler(['list', '--environment', environment, '--json'])
  let rows
  try {
    // Newest first, as wrangler lists them.
    rows = JSON.parse(list.stdout.slice(list.stdout.indexOf('[')))
  } catch {
    console.warn(`prune ${project}: could not list ${environment} deployments; skipped`)
    continue
  }
  for (const { Id } of rows.slice(keep)) {
    // --force: a deployment with a branch alias is refused without it. The
    // live production deployment is refused whatever is asked.
    const r = wrangler(['delete', Id, '--force'])
    if (r.status === 0) deleted++
    else failed++
  }
}
console.log(
  `prune ${project}: deleted ${deleted} old deployment(s)${failed ? `, ${failed} refused` : ''}; kept the newest ${keep}`
)
