@preconcurrency import AVFoundation
import Foundation

/// Records the default input device as 16 kHz mono and writes it to a WAV file for the
/// transcription providers. From PhemeMurmur.
final class AudioRecorder: @unchecked Sendable {
    static let sampleRate: Double = 16000
    static let channels: UInt32 = 1
    /// Shorter recordings are dropped as accidental presses.
    static let minDuration: Double = 0.5

    private let engine = AVAudioEngine()
    private var buffers: [AVAudioPCMBuffer] = []
    private let lock = NSLock()
    private(set) var isRecording = false

    func startRecording() throws {
        lock.lock()
        buffers.removeAll()
        lock.unlock()

        let inputNode = engine.inputNode
        let hardwareFormat = inputNode.outputFormat(forBus: 0)

        // Target format: 16kHz mono Float32
        guard let recordingFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: Self.sampleRate,
            channels: AVAudioChannelCount(Self.channels),
            interleaved: false
        ) else {
            throw RecorderError.formatError
        }

        guard let converter = AVAudioConverter(from: hardwareFormat, to: recordingFormat) else {
            throw RecorderError.converterError
        }

        inputNode.installTap(onBus: 0, bufferSize: 4096, format: hardwareFormat) { [weak self] buffer, _ in
            guard let self = self else { return }
            let frameCapacity = AVAudioFrameCount(
                Double(buffer.frameLength) * recordingFormat.sampleRate / hardwareFormat.sampleRate
            )
            guard let convertedBuffer = AVAudioPCMBuffer(
                pcmFormat: recordingFormat,
                frameCapacity: frameCapacity
            ) else { return }

            var error: NSError?
            converter.convert(to: convertedBuffer, error: &error) { _, outStatus in
                outStatus.pointee = .haveData
                return buffer
            }
            if error == nil {
                self.lock.lock()
                self.buffers.append(convertedBuffer)
                self.lock.unlock()
            }
        }

        engine.prepare()
        try engine.start()
        isRecording = true
    }

    func stopRecording() -> StopResult {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        isRecording = false

        lock.lock()
        let captured = buffers
        buffers.removeAll()
        lock.unlock()

        guard !captured.isEmpty else { return .noAudio }

        // Check total duration
        let totalFrames = captured.reduce(0) { $0 + Int($1.frameLength) }
        let duration = Double(totalFrames) / Self.sampleRate
        if duration < Self.minDuration {
            print("Recording too short (\(String(format: "%.1f", duration))s), skipping.")
            return .tooShort(duration)
        }

        // Write WAV
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("squire-voice-recording.wav")

        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: Self.sampleRate,
            AVNumberOfChannelsKey: Self.channels,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
        ]

        do {
            let audioFile = try AVAudioFile(forWriting: outputURL, settings: settings)
            for buffer in captured {
                try audioFile.write(from: buffer)
            }
            print("Saved recording: \(outputURL.path) (\(String(format: "%.1f", duration))s)")
            return .success(outputURL)
        } catch {
            print("Failed to write WAV: \(error)")
            return .noAudio
        }
    }

    enum StopResult {
        case success(URL)
        case noAudio
        case tooShort(Double)
    }

    enum RecorderError: Error {
        case formatError
        case converterError
    }
}
