import AVFoundation
import Combine
import CoreGraphics
import Foundation
import os
import Vision

@MainActor
final class FaceTracker: ObservableObject {
    @Published private(set) var status = "Камера выключена"
    @Published private(set) var active = false

    private(set) var parameters: [String: Float] = [:]
    private var capture: FaceCapture?
    private var requestID: UUID?
    private var lastFaceTime: TimeInterval?

    deinit {
        capture?.stop()
    }

    func start() {
        guard !active else { return }
        let id = UUID()
        requestID = id
        active = true
        status = "Включаем камеру…"

        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            startCapture(id)
        case .notDetermined:
            status = "Запрашиваем доступ к камере…"
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.requestID == id else { return }
                    if granted {
                        self.startCapture(id)
                    } else {
                        self.finish("Нет доступа к камере")
                    }
                }
            }
        case .denied, .restricted:
            finish("Нет доступа к камере")
        @unknown default:
            finish("Камера недоступна")
        }
    }

    func stop() {
        finish("Камера выключена")
    }

    private func startCapture(_ id: UUID) {
        status = "Включаем камеру…"
        let capture = FaceCapture { [weak self] event in
            DispatchQueue.main.async { [weak self] in
                guard let self, self.requestID == id else { return }
                self.receive(event)
            }
        }
        self.capture = capture
        capture.start()
    }

    private func finish(_ message: String) {
        requestID = nil
        capture?.stop()
        capture = nil
        parameters = [:]
        lastFaceTime = nil
        active = false
        status = message
    }

    private func receive(_ event: FaceCapture.Event) {
        switch event {
        case .started:
            status = "Ищем лицо…"
        case .failed(let message):
            finish(message)
        case .frame(let values, let time):
            if let values {
                lastFaceTime = time
                parameters = values.reduce(into: [:]) { result, parameter in
                    let (key, value) = parameter
                    let previous = parameters[key] ?? value
                    let smoothing: Float = key.hasPrefix("ParamAngle") ? 0.45 : 0.7
                    result[key] = previous + (value - previous) * smoothing
                }
                if status != "Лицо отслеживается" {
                    status = "Лицо отслеживается"
                }
            } else if let lastFaceTime, time - lastFaceTime >= 0.3 {
                parameters = [:]
                self.lastFaceTime = nil
                status = "Ищем лицо…"
            }
        }
    }
}

private final class FaceCapture: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    enum Event: Sendable {
        case started
        case failed(String)
        case frame([String: Float]?, TimeInterval)
    }

    private let queue = DispatchQueue(label: "WIIIII.FaceCapture", qos: .userInitiated)
    private let stopped = OSAllocatedUnfairLock(initialState: false)
    private let report: @Sendable (Event) -> Void
    // Capture and Vision state is confined to queue.
    private var session: AVCaptureSession?
    private var observers: [NSObjectProtocol] = []
    private var watchdog: DispatchSourceTimer?
    private var lastFrameTime: TimeInterval = 0
    private lazy var faceRectangles: VNDetectFaceRectanglesRequest = {
        let request = VNDetectFaceRectanglesRequest()
        request.revision = VNDetectFaceRectanglesRequestRevision3
        return request
    }()
    private lazy var landmarks = VNDetectFaceLandmarksRequest()

    init(report: @escaping @Sendable (Event) -> Void) {
        self.report = report
        super.init()
    }

    func start() {
        queue.async { self.configure() }
    }

    func stop() {
        stopped.withLock { $0 = true }
        queue.async { self.tearDown() }
    }

    private func configure() {
        guard !stopped.withLock({ $0 }) else { return }
        guard let camera = AVCaptureDevice.default(for: .video) else {
            report(.failed("Камера не найдена"))
            return
        }

        let session = AVCaptureSession()
        let input: AVCaptureDeviceInput
        do {
            input = try AVCaptureDeviceInput(device: camera)
        } catch {
            report(.failed("Камера недоступна"))
            return
        }

        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        guard session.canAddInput(input) else {
            report(.failed("Камера недоступна"))
            return
        }
        session.addInput(input)
        if session.canSetSessionPreset(.vga640x480) {
            session.sessionPreset = .vga640x480
        } else if session.canSetSessionPreset(.medium) {
            session.sessionPreset = .medium
        }
        guard session.canAddOutput(output) else {
            report(.failed("Не удалось настроить камеру"))
            return
        }
        session.addOutput(output)
        if let connection = output.connection(with: .video), connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = false
        }

        self.session = session
        output.setSampleBufferDelegate(self, queue: queue)
        observers = [
            observe(AVCaptureSession.runtimeErrorNotification, session: session, message: "Ошибка камеры"),
            observe(AVCaptureSession.wasInterruptedNotification, session: session, message: "Работа камеры прервана")
        ]

        guard !stopped.withLock({ $0 }) else {
            tearDown()
            return
        }
        session.startRunning()
        guard session.isRunning else {
            fail("Не удалось запустить камеру")
            return
        }
        guard !stopped.withLock({ $0 }) else {
            tearDown()
            return
        }
        report(.started)
        lastFrameTime = ProcessInfo.processInfo.systemUptime
        let watchdog = DispatchSource.makeTimerSource(queue: queue)
        watchdog.schedule(deadline: .now() + .seconds(1), repeating: .seconds(1), leeway: .milliseconds(200))
        watchdog.setEventHandler { [weak self] in
            guard let self, ProcessInfo.processInfo.systemUptime - self.lastFrameTime >= 3 else { return }
            self.fail("Камера перестала передавать кадры")
        }
        self.watchdog = watchdog
        watchdog.resume()
    }

    private func observe(_ name: Notification.Name, session: AVCaptureSession, message: String) -> NSObjectProtocol {
        NotificationCenter.default.addObserver(forName: name, object: session, queue: nil) { [weak self] _ in
            guard let self else { return }
            self.queue.async {
                guard self.session != nil else { return }
                self.fail(message)
            }
        }
    }

    private func fail(_ message: String) {
        report(.failed(message))
        tearDown()
    }

    private func tearDown() {
        watchdog?.cancel()
        watchdog = nil
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers.removeAll()
        for case let output as AVCaptureVideoDataOutput in session?.outputs ?? [] {
            output.setSampleBufferDelegate(nil, queue: nil)
        }
        session?.stopRunning()
        session = nil
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = ProcessInfo.processInfo.systemUptime
        // Process at most twelve frames per second, keeping only the latest camera frame.
        guard session != nil, !stopped.withLock({ $0 }), now - lastFrameTime >= 1.0 / 12,
              let buffer = CMSampleBufferGetImageBuffer(sample) else { return }
        lastFrameTime = now
        do {
            let handler = VNImageRequestHandler(cvPixelBuffer: buffer, orientation: .up)
            try handler.perform([faceRectangles])
            guard let face = faceRectangles.results?.max(by: {
                $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height
            }) else {
                report(.frame(nil, now))
                return
            }

            landmarks.inputFaceObservations = [face]
            try handler.perform([landmarks])
            let values = landmarks.results?.first.map {
                Self.parameters(
                    pose: face,
                    landmarks: $0.landmarks,
                    imageSize: CGSize(width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer))
                )
            }
            report(.frame(values, now))
        } catch {
            queue.async {
                guard self.session != nil else { return }
                self.fail("Не удалось распознать лицо")
            }
        }
    }

    private static func parameters(
        pose face: VNFaceObservation,
        landmarks: VNFaceLandmarks2D?,
        imageSize: CGSize
    ) -> [String: Float] {
        let roll = face.roll?.doubleValue ?? 0
        let faceSize = CGSize(
            width: face.boundingBox.width * imageSize.width,
            height: face.boundingBox.height * imageSize.height
        )
        let cosine = cos(roll)
        let sine = sin(roll)

        func openness(_ region: VNFaceLandmarkRegion2D?, closed: Double, open: Double) -> Float? {
            guard let region, region.pointCount >= 3 else { return nil }

            var minX = Double.infinity
            var maxX = -Double.infinity
            var minY = Double.infinity
            var maxY = -Double.infinity
            for point in region.normalizedPoints {
                let x = point.x * faceSize.width
                let y = point.y * faceSize.height
                let levelX = x * cosine + y * sine
                let levelY = y * cosine - x * sine
                minX = min(minX, levelX)
                maxX = max(maxX, levelX)
                minY = min(minY, levelY)
                maxY = max(maxY, levelY)
            }
            let width = maxX - minX
            guard width > 1 else { return nil }
            let ratio = (maxY - minY) / width
            return Float(min(1, max(0, (ratio - closed) / (open - closed))))
        }

        func angle(_ radians: Double) -> Float {
            Float(min(30, max(-30, radians * 180 / .pi)))
        }

        var values: [String: Float] = [
            "ParamAngleX": angle(face.yaw?.doubleValue ?? 0),
            "ParamAngleY": angle(-(face.pitch?.doubleValue ?? 0)),
            "ParamAngleZ": angle(roll)
        ]
        values["ParamEyeLOpen"] = openness(landmarks?.leftEye, closed: 0.13, open: 0.29)
        values["ParamEyeROpen"] = openness(landmarks?.rightEye, closed: 0.13, open: 0.29)
        values["ParamMouthOpenY"] = openness(landmarks?.innerLips, closed: 0.03, open: 0.4)
        return values
    }
}
