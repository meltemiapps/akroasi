#if os(iOS) || os(macOS)
import Foundation
import AVFoundation
import MediaToolbox

/// Copies the audio the player is playing, as it plays, for live captions. Attaches an `MTAudioProcessingTap` to
/// the item's audio track (before effects: the speech at its own pace, whatever the playback speed, on the episode's
/// timeline) and hands out PCM buffers stamped with their position in the episode. The audio stays in memory on
/// this device.
///
/// The tap callback runs on a real-time audio thread: it only copies samples and yields them to an AsyncStream;
/// conversion and recognition happen on the consumer's side.
public final class PlayerAudioTap: @unchecked Sendable {
    public struct Chunk: @unchecked Sendable {
        public let buffer: AVAudioPCMBuffer
        /// Where the chunk starts in the episode.
        public let time: CMTime
    }

    public let chunks: AsyncStream<Chunk>
    private let continuation: AsyncStream<Chunk>.Continuation
    private let lock = NSLock()
    private var format: AVAudioFormat?
    private weak var item: AVPlayerItem?

    public init() {
        (chunks, continuation) = AsyncStream.makeStream(of: Chunk.self, bufferingPolicy: .bufferingNewest(256))
    }

    public enum TapError: Error { case noAudioTrack, createFailed(OSStatus) }

    /// Starts copying the item's audio. Replaces any audio mix the item had (the app sets none).
    @MainActor
    public func attach(to item: AVPlayerItem) async throws {
        guard let track = try await item.asset.loadTracks(withMediaType: .audio).first else { throw TapError.noAudioTrack }
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: Unmanaged.passRetained(self).toOpaque(),
            init: { _, clientInfo, storageOut in storageOut.pointee = clientInfo },
            finalize: { tap in
                Unmanaged<PlayerAudioTap>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release()
            },
            prepare: { tap, _, description in
                let me = Unmanaged<PlayerAudioTap>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                me.setFormat(AVAudioFormat(streamDescription: description))
            },
            unprepare: { tap in
                Unmanaged<PlayerAudioTap>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue().setFormat(nil)
            },
            process: { tap, frames, _, bufferList, framesOut, flagsOut in
                var range = CMTimeRange()
                guard MTAudioProcessingTapGetSourceAudio(tap, frames, bufferList, flagsOut, &range, framesOut) == noErr else { return }
                let me = Unmanaged<PlayerAudioTap>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                me.deliver(UnsafeMutableAudioBufferListPointer(bufferList), frames: AVAudioFrameCount(framesOut.pointee), time: range.start)
            })
        var tap: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PreEffects, &tap)
        guard status == noErr, let tap else {
            Unmanaged.passUnretained(self).release() // balance passRetained: finalize never runs
            throw TapError.createFailed(status)
        }
        let params = AVMutableAudioMixInputParameters(track: track)
        params.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [params]
        item.audioMix = mix
        self.item = item
    }

    /// Stops copying and ends the stream.
    @MainActor
    public func detach() {
        item?.audioMix = nil
        item = nil
        continuation.finish()
    }

    private func setFormat(_ f: AVAudioFormat?) {
        lock.lock(); format = f; lock.unlock()
    }

    private func deliver(_ source: UnsafeMutableAudioBufferListPointer, frames: AVAudioFrameCount, time: CMTime) {
        lock.lock(); let format = self.format; lock.unlock()
        guard let format, frames > 0, let copy = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return }
        copy.frameLength = frames
        let target = UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList)
        for (i, src) in source.enumerated() where i < target.count {
            guard let from = src.mData, let to = target[i].mData else { continue }
            memcpy(to, from, Int(min(src.mDataByteSize, target[i].mDataByteSize)))
        }
        continuation.yield(Chunk(buffer: copy, time: time))
    }
}
#endif
