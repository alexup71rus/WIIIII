import { cp, mkdir, readFile, writeFile } from 'node:fs/promises'
import { createHash } from 'node:crypto'

await cp('../Sources/WIIIII/Resources', 'assets', { recursive: true })
const vision = 'node_modules/@mediapipe/tasks-vision'
await mkdir('vendor', { recursive: true })
await cp(vision + '/vision_bundle.mjs', 'vendor/vision_bundle.mjs')
await cp(vision + '/wasm', 'vendor/wasm', { recursive: true })
const model = 'vendor/face_landmarker.task'
const url = 'https://storage.googleapis.com/mediapipe-models/face_landmarker/face_landmarker/float16/1/face_landmarker.task'
const data = await readFile(model).catch(async () => {
  const response = await fetch(url)
  if (!response.ok) throw Error('MediaPipe ' + response.status)
  return Buffer.from(await response.arrayBuffer())
})
if (createHash('sha256').update(data).digest('hex') !== '64184e229b263107bc2b804c6625db1341ff2bb731874b0bcc2fe6544e0bc9ff')
  throw Error('Invalid Face Landmarker model')
await writeFile(model, data)
