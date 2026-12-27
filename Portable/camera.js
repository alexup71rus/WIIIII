export async function makeDetector() {
  const { FaceLandmarker, FilesetResolver } = await import('./vendor/vision_bundle.mjs')
  const files = await FilesetResolver.forVisionTasks(new URL('./vendor/wasm', import.meta.url).href)
  return FaceLandmarker.createFromOptions(files, {
    baseOptions: { modelAssetPath: new URL('./vendor/face_landmarker.task', import.meta.url).href },
    runningMode: 'VIDEO', numFaces: 1, outputFaceBlendshapes: true
  })
}

function parameters(result) {
  const points = result.faceLandmarks[0]
  if (!points) return null
  const left = points[33], right = points[263], nose = points[1]
  const width = Math.max(0.01, right.x - left.x)
  const centerY = (right.y + left.y) / 2
  const shape = Object.fromEntries(result.faceBlendshapes[0].categories.map(c => [c.categoryName, c.score]))
  return {
    ParamAngleX: 120 * ((right.x + left.x) / 2 - nose.x) / width,
    ParamAngleY: 105 * (0.23 - (nose.y - centerY) / width),
    ParamAngleZ: Math.atan2(right.y - left.y, width) * 180 / Math.PI,
    ParamEyeLOpen: 1 - shape.eyeBlinkLeft, ParamEyeROpen: 1 - shape.eyeBlinkRight,
    ParamMouthOpenY: shape.jawOpen * 1.8,
    ParamMouthForm: shape.mouthSmileLeft + shape.mouthSmileRight - shape.mouthPucker
  }
}

export async function startCamera(update, status) {
  status('Включаем камеру…')
  const video = document.createElement('video')
  video.muted = true
  let detector, timer, stopped = false
  function stop() {
    if (stopped) return
    stopped = true
    clearTimeout(timer)
    video.srcObject?.getTracks().forEach(track => track.stop())
    video.srcObject = null
    detector?.close()
    update(null)
  }
  function tick() {
    if (stopped) return
    try {
      const pose = parameters(detector.detectForVideo(video, performance.now()))
      status(pose ? 'Лицо в кадре' : 'Ищем лицо…')
      update(pose)
      timer = setTimeout(tick, 50)
    } catch { stop(); status('Камера недоступна', true) }
  }
  try {
    detector = await makeDetector()
    video.srcObject = await navigator.mediaDevices.getUserMedia({ video: { width: 640, height: 480 }, audio: false })
    video.srcObject.getVideoTracks()[0].onended = () => { stop(); status('Камера отключена', true) }
    await video.play()
    tick()
    return stop
  } catch (error) {
    stop()
    throw error
  }
}
