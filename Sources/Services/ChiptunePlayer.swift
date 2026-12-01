import AVFoundation

/// Tiny chiptune bleeps generated in code (square waves), so there are no audio
/// files or licenses. The audio engine only runs while a sound plays.
@MainActor
final class ChiptunePlayer {
    enum Cue {
        case focusStart, focusEnd, breakEnd, celebrate
    }

    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    private let settings: AppSettings
    private var stopWork: DispatchWorkItem?

    init(settings: AppSettings) {
        self.settings = settings
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
    }

    func play(_ cue: Cue) {
        guard settings.soundsEnabled, let buffer = makeBuffer(notes(for: cue)) else { return }
        do {
            if !engine.isRunning { try engine.start() }
        } catch {
            Log.timer.error("sound engine failed: \(error.localizedDescription, privacy: .public)")
            return
        }
        node.scheduleBuffer(buffer, at: nil, options: .interrupts)
        node.play()

        // Stop the engine shortly after the sound ends so it isn't idling.
        stopWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                self?.node.stop()
                self?.engine.stop()
            }
        }
        stopWork = work
        let seconds = Double(buffer.frameLength) / format.sampleRate + 0.2
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    /// (frequency Hz, seconds). 0 Hz = rest.
    private func notes(for cue: Cue) -> [(Double, Double)] {
        let c5 = 523.25, e5 = 659.25, g5 = 783.99, c6 = 1046.5, a5 = 880.0
        switch cue {
        case .focusStart: return [(c5, 0.07), (e5, 0.07), (g5, 0.12)]
        case .focusEnd: return [(g5, 0.08), (e5, 0.08), (c5, 0.08), (0, 0.04), (c6, 0.18)]
        case .breakEnd: return [(e5, 0.07), (g5, 0.12)]
        case .celebrate: return [(c5, 0.06), (e5, 0.06), (g5, 0.06), (c6, 0.06), (a5, 0.06), (c6, 0.16)]
        }
    }

    private func makeBuffer(_ notes: [(Double, Double)]) -> AVAudioPCMBuffer? {
        let rate = format.sampleRate
        let total = notes.reduce(0) { $0 + Int($1.1 * rate) }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(total)),
              let data = buffer.floatChannelData?[0] else { return nil }
        var i = 0
        for (freq, duration) in notes {
            let count = Int(duration * rate)
            for n in 0..<count {
                var sample: Float = 0
                if freq > 0 {
                    let phase = (Double(n) * freq / rate).truncatingRemainder(dividingBy: 1)
                    sample = phase < 0.5 ? 1 : -1
                    // Short fade in/out to avoid clicks.
                    let env = min(1, Double(n) / 200, Double(count - n) / 400)
                    sample *= Float(0.12 * env)
                }
                data[i] = sample
                i += 1
            }
        }
        buffer.frameLength = AVAudioFrameCount(total)
        return buffer
    }
}
