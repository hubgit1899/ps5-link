import Cocoa

func trafficRate(_ value: Double?) -> String {
    guard let value else { return "—" }
    if value < 1 { return String(format: "%.0f KB/s", value * 1000) }
    return String(format: "%.2f MB/s", value)
}

// A bounded, in-memory history. No polling, network access, or animation of its own.
final class TrafficGraph: NSView {
    struct Sample { let time: TimeInterval; let download: Double; let upload: Double }
    var samples: [Sample] = []
    var active = false { didSet { if active != oldValue { needsDisplay = true } } }
    var inactiveMessage = "Sharing is off" { didSet { if inactiveMessage != oldValue { needsDisplay = true } } }
    func clear() { if !samples.isEmpty { samples.removeAll(keepingCapacity: true); needsDisplay = true } }
    func append(download: Double, upload: Double) {
        let now = ProcessInfo.processInfo.systemUptime
        samples.removeAll { now - $0.time > 60 }
        samples.append(Sample(time: now, download: download, upload: upload))
        if samples.count > 61 { samples.removeFirst(samples.count - 61) }
        needsDisplay = true
    }
    override func draw(_ dirtyRect: NSRect) {
        let area = bounds.insetBy(dx: 1, dy: 3)
        let baseline = NSBezierPath()
        baseline.move(to: NSPoint(x: area.minX, y: area.minY))
        baseline.line(to: NSPoint(x: area.maxX, y: area.minY))
        NSColor.separatorColor.setStroke(); baseline.stroke()
        guard samples.count > 1 else {
            let text = active ? "Collecting traffic…" : inactiveMessage
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10), .foregroundColor: NSColor.secondaryLabelColor]
            let size = (text as NSString).size(withAttributes: attrs)
            (text as NSString).draw(at: NSPoint(x: (bounds.width-size.width)/2, y: (bounds.height-size.height)/2), withAttributes: attrs)
            return
        }
        let top = max(0.1, samples.map { max($0.download, $0.upload) }.max() ?? 0.1) * 1.15
        let now = ProcessInfo.processInfo.systemUptime
        for upload in [true, false] {
            let line = NSBezierPath(); line.lineWidth = 1.5; line.lineJoinStyle = .round
            for (index, sample) in samples.enumerated() {
                let x = area.maxX - CGFloat(min(60, now - sample.time) / 60) * area.width
                let y = area.minY + CGFloat((upload ? sample.upload : sample.download) / top) * area.height
                if index == 0 { line.move(to: NSPoint(x: x, y: y)) } else { line.line(to: NSPoint(x: x, y: y)) }
            }
            (upload ? NSColor.systemBlue : NSColor.systemGreen).setStroke(); line.stroke()
        }
    }
}
