import Foundation
import Darwin
import Security
import SystemConfiguration

@_silgen_name("launch_activate_socket")
func activateSocket(_ name: UnsafePointer<CChar>, _ fds: UnsafeMutablePointer<UnsafeMutablePointer<Int32>?>, _ count: UnsafeMutablePointer<Int>) -> Int32

struct ControllerConfig: Decodable { let uid: UInt32; let cdhash: String }

func authorizedPeer(_ fd: Int32, config: ControllerConfig) -> Bool {
    var uid: uid_t = 0, gid: gid_t = 0, consoleUID: uid_t = 0, consoleGID: gid_t = 0
    _ = SCDynamicStoreCopyConsoleUser(nil, &consoleUID, &consoleGID)
    guard getpeereid(fd, &uid, &gid) == 0, uid == config.uid, uid == consoleUID else { return false }
    // The kernel's audit token identifies this exact process, avoiding PID reuse races.
    var token = [UInt8](repeating: 0, count: 32)
    var size = socklen_t(token.count)
    guard getsockopt(fd, SOL_LOCAL, LOCAL_PEERTOKEN, &token, &size) == 0, size == 32 else { return false }
    var guest: SecCode?
    let attributes = [kSecGuestAttributeAudit: Data(token)] as CFDictionary
    guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &guest) == errSecSuccess, let guest else { return false }
    var requirement: SecRequirement?
    guard config.cdhash.range(of: "^[0-9a-f]{40}$", options: .regularExpression) != nil,
          SecRequirementCreateWithString("cdhash H\"\(config.cdhash)\"" as CFString, [], &requirement) == errSecSuccess,
          let requirement else { return false }
    return SecCodeCheckValidity(guest, [], requirement) == errSecSuccess
}

func handleRequest(_ request: ControlRequest) -> ControlReply {
    guard validControlRequest(request) else { return ControlReply(ok: false, message: "Unsupported request.") }
    if request.action == "ping" { return ControlReply(ok: true, message: "Ready") }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/bash")
    process.arguments = [controlInstall + "/helper.sh", request.action] + (request.adapter.map { [$0] } ?? [])
    process.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LC_ALL": "C"]
    let pipe = Pipe(); process.standardOutput = pipe; process.standardError = pipe
    do {
        try process.run()
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return ControlReply(ok: process.terminationStatus == 0, message: String(decoding: output.prefix(3000), as: UTF8.self))
    } catch { return ControlReply(ok: false, message: "Could not run the sharing service: \(error.localizedDescription)") }
}

@main
struct ControllerMain {
    static func main() {
        guard geteuid() == 0,
              let bytes = try? Data(contentsOf: URL(fileURLWithPath: controlInstall + "/config.json")),
              let config = try? JSONDecoder().decode(ControllerConfig.self, from: bytes) else { exit(1) }
        var sockets: UnsafeMutablePointer<Int32>?
        var count = 0
        guard activateSocket("Control", &sockets, &count) == 0, count == 1, let sockets else { exit(1) }
        let listener = sockets[0]; free(sockets)
        _ = fcntl(listener, F_SETFD, FD_CLOEXEC)
        defer { close(listener) }
        while true {
            // launchd owns the listener; this process exits after 15 seconds idle.
            var event = pollfd(fd: listener, events: Int16(POLLIN), revents: 0)
            guard poll(&event, 1, 15_000) > 0 else { return }
            let fd = accept(listener, nil, nil)
            guard fd >= 0 else { continue }
            configureSocket(fd, seconds: 3)
            if authorizedPeer(fd, config: config) {
                do {
                    let request = try JSONDecoder().decode(ControlRequest.self, from: readMessage(fd))
                    // Validate the peer again after reading, before making any changes.
                    if authorizedPeer(fd, config: config) { try sendMessage(handleRequest(request), to: fd) }
                } catch { try? sendMessage(ControlReply(ok: false, message: "Invalid request."), to: fd) }
            } else { try? sendMessage(ControlReply(ok: false, message: "This app or user has not been approved. Set up the sharing service again."), to: fd) }
            close(fd)
        }
    }
}
