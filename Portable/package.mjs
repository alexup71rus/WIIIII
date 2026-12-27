import { packager } from '@electron/packager'
import { access } from 'node:fs/promises'

const platform = process.argv[2] || process.platform
if (!['linux', 'win32'].includes(platform)) throw Error('Use npm run package -- win32 or linux')
for (const file of ['engine/core.js', 'vendor/face_landmarker.task', 'assets/Models.json']) await access(file)
await packager({
  name: 'WIIIII', dir: '.', arch: 'x64', platform, out: '../dist', overwrite: true,
  icon: platform === 'win32' ? 'icon.ico' : undefined,
  asar: true,
  ignore: [/\.test\.js$/, /^\/(?:prepare|package)\.mjs$/, /^\/engine\/build\.sh$/, /^\/package-lock\.json$/]
})
