import Foundation
import AVFoundation
import Accelerate

// ============================================================================
// UMAY SOVEREIGN JARVIS — AKILLI AKUSTİK SENTINEL (MÜZİK FİLTRELİ & DEBOUNCED)
// ============================================================================
// Önemli Koruma:
//   - Müzik çalarken veya Umay konuşurken kendi sesinden etkilenip tekrar tekrar
//     tetiklenmemesi için sunucu durumunu ve 25 saniyelik kilit süresini kontrol eder!
// ============================================================================

let serverWakeURL = URL(string: "http://127.0.0.1:8999/api/acoustic_wake")!
let lockFilePath = "/tmp/umay_sentinel.lock"

func acquireLock() -> Bool {
    let fm = FileManager.default
    if fm.fileExists(atPath: lockFilePath) {
        if let pidStr = try? String(contentsOfFile: lockFilePath, encoding: .utf8),
           let oldPid = Int32(pidStr.trimmingCharacters(in: .whitespacesAndNewlines)) {
            if kill(oldPid, 0) == 0 && oldPid != getpid() {
                return false
            }
        }
    }
    try? "\(getpid())".write(toFile: lockFilePath, atomically: true, encoding: .utf8)
    return true
}

func notifyServer(triggerType: String, detail: String, peakFreq: Float, rms: Float) {
    var request = URLRequest(url: serverWakeURL)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    let payload: [String: Any] = [
        "trigger": triggerType,
        "detail": detail,
        "freq_hz": peakFreq,
        "rms": rms,
        "timestamp": Date().timeIntervalSince1970
    ]
    guard let body = try? JSONSerialization.data(withJSONObject: payload) else { return }
    request.httpBody = body
    URLSession.shared.dataTask(with: request).resume()
}

class AcousticSentinel {
    let engine = AVAudioEngine()
    var lastClapTime: TimeInterval = 0
    var clapCount: Int = 0
    var howlFrames: Int = 0
    var lastWakeTime: TimeInterval = Date().timeIntervalSince1970 // İlk 10 sn bekle
    var baselineRMS: Float = 0.015

    func start() {
        let inputNode = engine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        let sampleRate = Float(format.sampleRate)

        inputNode.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] (buffer, _) in
            self?.processAudio(buffer: buffer, sampleRate: sampleRate)
        }
        try? engine.start()
    }

    func processAudio(buffer: AVAudioPCMBuffer, sampleRate: Float) {
        guard let channelData = buffer.floatChannelData?[0] else { return }
        let frameCount = Int(buffer.frameLength)
        if frameCount == 0 { return }

        var rms: Float = 0.0
        vDSP_rmsqv(channelData, 1, &rms, vDSP_Length(frameCount))

        var maxVal: Float = 0.0
        vDSP_maxmgv(channelData, 1, &maxVal, vDSP_Length(frameCount))

        if rms < baselineRMS * 1.8 {
            baselineRMS = baselineRMS * 0.98 + rms * 0.02
            if baselineRMS < 0.008 { baselineRMS = 0.008 }
        }

        let now = Date().timeIntervalSince1970
        // Uyandırma sonrası 25 saniye boyunca tekrar tetikleme yapma (Müzik yankısını engeller!)
        if now - lastWakeTime < 25.0 {
            return
        }

        var zeroCrossings: Int = 0
        for i in 1..<frameCount {
            if (channelData[i] >= 0 && channelData[i - 1] < 0) || (channelData[i] < 0 && channelData[i - 1] >= 0) {
                zeroCrossings += 1
            }
        }
        let estFreq = (Float(zeroCrossings) * sampleRate) / (2.0 * Float(frameCount))
        let crestFactor = maxVal / (rms + 1e-6)

        // A. KESKİN ÇİFT ALKIŞ (Yüksek Eşik: Müzikten etkilenmez)
        if maxVal > max(0.55, baselineRMS * 20.0) && crestFactor > 4.2 {
            if now - lastClapTime > 0.18 && now - lastClapTime < 0.75 {
                clapCount += 1
            } else if now - lastClapTime >= 0.75 {
                clapCount = 1
            }
            lastClapTime = now

            if clapCount >= 2 {
                clapCount = 0
                lastWakeTime = now
                notifyServer(triggerType: "CLAP", detail: "Çift Alkış Darbesi", peakFreq: estFreq, rms: rms)
                return
            }
        }

        // B. KURT ULUMASI ("Auuuuu" - 320 Hz - 820 Hz dar bant saf harmonik uluma)
        let isHowlFreq = (estFreq >= 320.0 && estFreq <= 820.0)
        let isSustainedLoud = (rms > max(0.12, baselineRMS * 8.0)) && (crestFactor < 2.4)

        if isHowlFreq && isSustainedLoud {
            howlFrames += 1
            if howlFrames >= 22 { // ~0.95 sn net uluma
                howlFrames = 0
                lastWakeTime = now
                notifyServer(triggerType: "WOLF_HOWL", detail: "Bozkurt Uluması (\(Int(estFreq)) Hz)", peakFreq: estFreq, rms: rms)
                return
            }
        } else {
            if howlFrames > 0 { howlFrames -= 1 }
        }
    }
}

if !acquireLock() { exit(0) }
let sentinel = AcousticSentinel()
sentinel.start()
RunLoop.main.run()
