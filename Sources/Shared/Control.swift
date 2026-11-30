import Foundation
import Darwin

let controlSocket = "/private/var/run/local.ps5link.controller.sock"
let controlInstall = "/Library/PrivilegedHelperTools/local.ps5link.controller"
struct ControlRequest: Codable { let action: String; let adapter: String? }
struct ControlReply: Codable { let ok: Bool; let message: String }
enum ControlFailure: Error { case unavailable, rejected(String) }

func configureSocket(_ fd: Int32, seconds: Int) {
    var timeout = timeval(tv_sec: seconds, tv_usec: 0)
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
    var one: Int32 = 1
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
    _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
}
func readMessage(_ fd: Int32) throws -> Data {
    var data = Data(); var byte: UInt8 = 0
    while data.count < 4096 {
        guard recv(fd, &byte, 1, 0) == 1 else { throw ControlFailure.unavailable }
        if byte == 10 { return data }
        data.append(byte)
    }
    throw ControlFailure.rejected("Request too large.")
}
func sendMessage<T: Encodable>(_ value: T, to fd: Int32) throws {
    var data = try JSONEncoder().encode(value); data.append(10)
    try data.withUnsafeBytes { bytes in
        var offset = 0
        while offset < bytes.count {
            let n = send(fd, bytes.baseAddress!.advanced(by: offset), bytes.count - offset, 0)
            guard n > 0 else { throw ControlFailure.unavailable }
            offset += n
        }
    }
}
func requestControl(_ action: String, adapter: String? = nil) throws -> ControlReply {
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { throw ControlFailure.unavailable }
    defer { close(fd) }
    configureSocket(fd, seconds: 60)
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
    withUnsafeMutableBytes(of: &address.sun_path) { bytes in
        bytes.copyBytes(from: Array(controlSocket.utf8) + [0])
    }
    let connected = withUnsafePointer(to: &address) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
    }
    guard connected == 0 else { throw ControlFailure.unavailable }
    var uid: uid_t = 0, gid: gid_t = 0
    guard getpeereid(fd, &uid, &gid) == 0, uid == 0 else { throw ControlFailure.rejected("The sharing service is not owned by macOS administrator.") }
    try sendMessage(ControlRequest(action: action, adapter: adapter), to: fd)
    return try JSONDecoder().decode(ControlReply.self, from: readMessage(fd))
}

func validControlRequest(_ request: ControlRequest) -> Bool {
    switch request.action {
    case "ping", "stop": return request.adapter == nil
    case "start": return request.adapter == "auto" || request.adapter?.range(of: "^en[0-9]{1,4}$", options: .regularExpression) != nil
    default: return false
    }
}
