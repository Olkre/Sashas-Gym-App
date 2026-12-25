import { execFileSync } from 'node:child_process'

const privateExportPaths = ['expo/backups/', ':(glob)expo/prod-export*.zip']
const git = (...args) => execFileSync('git', args, { encoding: 'utf8' }).trim()

const tracked = git('ls-files', '--', ...privateExportPaths)
const history = git('log', '--all', '--full-history', '-1', '--format=%h', '--', ...privateExportPaths)

if (tracked) {
  console.error('Private export paths are still tracked:\n' + tracked)
}
if (history) {
  console.error('At least one local Git ref contains private export paths. Run this check in the repository you intend to publish.')
}

if (tracked || history) {
  process.exitCode = 1
} else {
  console.log('No known private export paths are tracked or present in reachable Git history.')
}
