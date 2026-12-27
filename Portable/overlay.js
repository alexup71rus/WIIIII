import { createAvatar } from './engine/renderer.js'

let avatar, canvas, pose, revision = 0
function draw() {
  if (!avatar) return
  const w = Math.round(innerWidth * devicePixelRatio), h = Math.round(innerHeight * devicePixelRatio)
  if (canvas.width !== w || canvas.height !== h) { canvas.width = w; canvas.height = h }
  avatar.draw(pose || {}, 1)
}
window.studio.onModel(async data => {
  const request = ++revision
  const target = document.createElement('canvas')
  const next = await createAvatar(target, data.moc, data.textures)
  if (request !== revision) { next.dispose(); return }
  avatar?.dispose()
  avatar = next
  canvas = target
  document.body.replaceChildren(canvas)
  draw()
  window.studio.ready()
})
window.studio.onFrame(values => { pose = values; draw() })
window.addEventListener('resize', draw)
