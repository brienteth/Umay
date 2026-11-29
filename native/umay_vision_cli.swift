import Foundation
import AVFoundation
import Vision
import AppKit

// ============================================================================
// UMAY — DOĞRUDAN AVFOUNDATION CANLI KAMERA + APPLE VISION CİSİM & EL JESTİ MOTORU
// ============================================================================
// Tarayıcıya (WebView canvas'a) hiç ihtiyaç duymadan doğrudan Mac'in kamerasından
// yüksek çözünürlüklü canlı kare çeker (0-byte sorununu %100 çözer!) ve
// M1 Apple Neural Engine ile kişi sayısı, el hareketi ve cisimleri JSON döner!
// ============================================================================

let TR_LABELS: [String: String] = [
    "person": "Kişi", "people": "İnsanlar", "face": "Yüz", "glasses": "Gözlük", "eyeglasses": "Gözlük", "sunglasses": "Güneş Gözlüğü",
    "computer": "Bilgisayar", "laptop": "Dizüstü Bilgisayar", "desktop_computer": "Masaüstü Bilgisayar",
    "monitor": "Monitör", "display": "Ekran", "screen": "Ekran", "television": "Televizyon",
    "keyboard": "Klavye", "computer_keyboard": "Klavye", "mouse": "Bilgisayar Faresi",
    "telephone": "Telefon", "cellular_telephone": "Cep Telefonu", "smartphone": "Cep Telefonu", "mobile_phone": "Cep Telefonu",
    "mug": "Kupa Bardak", "cup": "Fincan", "coffee_cup": "Kahve Fincanı", "glass": "Cam Bardak", "teacup": "Çay Bardağı",
    "bottle": "Şişe", "water_bottle": "Su Şişesi", "drink": "İçecek", "beverage": "İçecek",
    "book": "Kitap", "notebook": "Defter", "paper": "Kağıt", "pen": "Kalem", "pencil": "Kalem",
    "chair": "Sandalye", "armchair": "Koltuk", "couch": "Kanepe", "sofa": "Kanepe",
    "table": "Masa", "desk": "Çalışma Masası", "furniture": "Mobilya",
    "lamp": "Lamba", "light": "Işık", "plant": "Bitki", "houseplant": "Ev Bitkisi",
    "cat": "Kedi", "dog": "Köpek", "watch": "Saat", "clock": "Saat",
    "headphones": "Kulaklık", "earphones": "Kulaklık", "microphone": "Mikrofon", "speaker": "Hoparlör",
    "bag": "Çanta", "backpack": "Sırt Çantası", "keys": "Anahtar", "wallet": "Cüzdan",
    "hat": "Şapka", "cap": "Şapka", "scissors": "Makas", "apple": "Elma", "fruit": "Meyve",
    "food": "Yiyecek", "plate": "Tabak", "bowl": "Kase", "remote_control": "Kumanda",
    "game_controller": "Oyun Kolu", "camera": "Kamera", "guitar": "Gitar", "pillow": "Yastık",
    "curtain": "Perde", "door": "Kapı", "window": "Pencere", "shirt": "Tişört / Gömlek", "jacket": "Ceket"
]

func classifyHandGesture(_ obs: VNHumanHandPoseObservation) -> String {
    guard let wrist = try? obs.recognizedPoint(.wrist), wrist.confidence > 0.3 else { return "NONE" }
    func isFingerExtended(tip: VNHumanHandPoseObservation.JointName, pip: VNHumanHandPoseObservation.JointName) -> Bool {
        guard let t = try? obs.recognizedPoint(tip),
              let p = try? obs.recognizedPoint(pip),
              t.confidence > 0.3, p.confidence > 0.3 else { return false }
        return hypot(t.location.x - wrist.location.x, t.location.y - wrist.location.y) > hypot(p.location.x - wrist.location.x, p.location.y - wrist.location.y) * 1.12
    }
    let indexUp  = isFingerExtended(tip: .indexTip,  pip: .indexPIP)
    let middleUp = isFingerExtended(tip: .middleTip, pip: .middlePIP)
    let ringUp   = isFingerExtended(tip: .ringTip,   pip: .ringPIP)
    let littleUp = isFingerExtended(tip: .littleTip, pip: .littlePIP)
    var thumbUp = false
    if let tTip = try? obs.recognizedPoint(.thumbTip), let tMp = try? obs.recognizedPoint(.thumbMP),
       tTip.confidence > 0.3, tMp.confidence > 0.3 {
        thumbUp = (tTip.location.y > tMp.location.y + 0.04)
    }
    let upCount = [indexUp, middleUp, ringUp, littleUp].filter { $0 }.count
    if upCount >= 4 { return "OPEN_PALM" }
    if indexUp && middleUp && !ringUp && !littleUp { return "PEACE" }
    if thumbUp && upCount == 0 { return "THUMBS_UP" }
    if upCount == 0 { return "FIST" }
    return "HAND_VISIBLE"
}

func analyzePixelBuffer(_ pixelBuffer: CVPixelBuffer) -> [String: Any] {
    let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])
    let faceReq = VNDetectFaceRectanglesRequest()
    let humanReq = VNDetectHumanRectanglesRequest()
    let handReq = VNDetectHumanHandPoseRequest()
    handReq.maximumHandCount = 2
    let classifyReq = VNClassifyImageRequest()
    try? handler.perform([faceReq, humanReq, handReq, classifyReq])

    let facesCount = faceReq.results?.count ?? 0
    let humansCount = humanReq.results?.count ?? 0
    let personTotal = max(facesCount, humansCount)
    let handResults = handReq.results ?? []
    let handsCount = handResults.count

    var detectedGesture = "NONE"
    if let firstHand = handResults.first {
        detectedGesture = classifyHandGesture(firstHand)
    }

    var detectedTr: [String] = []
    if let classifications = classifyReq.results {
        for obs in classifications where obs.confidence >= 0.12 {
            let idLow = obs.identifier.lowercased()
            if let tr = TR_LABELS[idLow] {
                if !detectedTr.contains(tr) && tr != "Kişi" && tr != "Yüz" {
                    detectedTr.append(tr)
                }
            } else {
                for (k, v) in TR_LABELS {
                    if idLow.contains(k) && !detectedTr.contains(v) && v != "Kişi" && v != "Yüz" {
                        detectedTr.append(v)
                        break
                    }
                }
            }
            if detectedTr.count >= 8 { break }
        }
    }

    return [
        "faces_count": facesCount,
        "person_count": personTotal,
        "hands_count": handsCount,
        "gesture": detectedGesture,
        "objects": detectedTr
    ]
}

class LiveCameraDaemon: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    let ciContext = CIContext()
    var lastPostTime: TimeInterval = 0
    var lastFrameSaveTime: TimeInterval = 0

    func start() {
        session.sessionPreset = .vga640x480
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device) else {
            print("[UMAY VISION] Kamera bulunamadı.")
            exit(1)
        }
        if session.canAddInput(input) { session.addInput(input) }

        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        let q = DispatchQueue(label: "com.umay.vision.queue")
        output.setSampleBufferDelegate(self, queue: q)
        if session.canAddOutput(output) { session.addOutput(output) }

        session.startRunning()
        print("[UMAY VISION DAEMON] Gizli canlı kamera & Apple Neural Engine aktif!")
    }

    func saveLatestJpeg(_ pixelBuffer: CVPixelBuffer) {
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        guard let cgImage = ciContext.createCGImage(ciImage, from: ciImage.extent) else { return }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        guard let jpegData = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.55]) else { return }
        let tmpPath = "/tmp/umay_cam_latest.jpg.tmp"
        let dstPath = "/tmp/umay_cam_latest.jpg"
        try? jpegData.write(to: URL(fileURLWithPath: tmpPath))
        try? FileManager.default.removeItem(atPath: dstPath)
        try? FileManager.default.moveItem(atPath: tmpPath, toPath: dstPath)
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = Date().timeIntervalSince1970
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        if now - lastFrameSaveTime >= 0.35 {
            lastFrameSaveTime = now
            saveLatestJpeg(pixelBuffer)
        }

        if now - lastPostTime < 1.3 { return }
        lastPostTime = now

        let res = analyzePixelBuffer(pixelBuffer)

        guard let url = URL(string: "http://127.0.0.1:8999/api/vision_native") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: res)
        URLSession.shared.dataTask(with: req).resume()
    }
}

let daemon = LiveCameraDaemon()
daemon.start()
RunLoop.main.run()
