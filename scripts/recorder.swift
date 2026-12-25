import AppKit
import ScreenCaptureKit

// recorder <pid> <seconds> <out.mp4> [x,y,width,height]
// Records the main display with only the windows of one process in it. Everything else is a plain background.

final class RecordingDelegate: NSObject, SCRecordingOutputDelegate, SCStreamDelegate {
    var finished: CheckedContinuation<Void, Never>?
    func recordingOutputDidFinishRecording(_ output: SCRecordingOutput) { finished?.resume(); finished = nil }
    func recordingOutput(_ output: SCRecordingOutput, didFailWithError error: Error) { fail("recording failed: \(error)") }
    func stream(_ stream: SCStream, didStopWithError error: Error) { fail("capture stopped: \(error)") }
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

// SCStreamConfiguration does not retain its background colour, so it has to outlive the stream.
let background = CGColor(gray: 0.92, alpha: 1)

@main
struct Recorder {
    static func main() async throws {
        let arguments = CommandLine.arguments
        guard arguments.count >= 4, let pid = pid_t(arguments[1]), let seconds = Double(arguments[2]) else {
            fail("usage: recorder <pid> <seconds> <out.mp4> [x,y,width,height]")
        }
        _ = CGMainDisplayID() // connects to the window server, which ScreenCaptureKit needs

        var target: (SCRunningApplication, SCDisplay)?
        for _ in 0..<100 where target == nil {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            if let app = content.applications.first(where: { $0.processID == pid }),
               let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) {
                target = (app, display)
            } else {
                try await Task.sleep(for: .milliseconds(100))
            }
        }
        guard let (app, display) = target else { fail("process \(pid) has no window on screen") }

        var region = CGRect(origin: .zero, size: display.frame.size)
        if arguments.count > 4, !arguments[4].isEmpty {
            let parts = arguments[4].split(separator: ",").compactMap { Double($0) }
            guard parts.count == 4 else { fail("the crop must be x,y,width,height") }
            region = CGRect(x: parts[0], y: parts[1], width: parts[2], height: parts[3])
        }

        let configuration = SCStreamConfiguration()
        configuration.sourceRect = region
        configuration.width = Int(region.width) * 2
        configuration.height = Int(region.height) * 2
        configuration.showsCursor = false
        configuration.backgroundColor = background

        let delegate = RecordingDelegate()
        let filter = SCContentFilter(display: display, including: [app], exceptingWindows: [])
        let stream = SCStream(filter: filter, configuration: configuration, delegate: delegate)
        let recording = SCRecordingOutputConfiguration()
        recording.outputURL = URL(fileURLWithPath: arguments[3])
        recording.outputFileType = .mp4
        let output = SCRecordingOutput(configuration: recording, delegate: delegate)
        try stream.addRecordingOutput(output)
        try await stream.startCapture()
        try await Task.sleep(for: .seconds(seconds))
        await withCheckedContinuation { continuation in
            delegate.finished = continuation
            do { try stream.removeRecordingOutput(output) } catch { fail("could not finish the recording: \(error)") }
        }
        try? await stream.stopCapture()
    }
}
