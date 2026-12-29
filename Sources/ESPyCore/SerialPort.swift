import Foundation

/// An open serial port, read in the background.
public final class SerialPort {
    private let descriptor: Int32
    private let queue = DispatchQueue(label: "serial-port")
    private let source: DispatchSourceRead
    private let closed = DispatchSemaphore(value: 0)

    /// `onData` and `onDisconnect` are called on a background queue.
    public init(path: String, baud: Int = 115_200,
                onData: @escaping (Data) -> Void,
                onDisconnect: @escaping () -> Void) throws {
        let fd = Darwin.open(path, O_RDWR | O_NOCTTY | O_NONBLOCK)
        guard fd >= 0 else { throw FlashError("Could not open \(path): \(String(cString: strerror(errno)))") }

        var settings = termios()
        // Exclusive access, so two programs do not split the log between them.
        guard ioctl(fd, TIOCEXCL) == 0, tcgetattr(fd, &settings) == 0 else {
            Darwin.close(fd)
            throw FlashError("\(path) is not available. Is another monitor using it?")
        }
        cfmakeraw(&settings)
        settings.c_cflag |= tcflag_t(CLOCAL | CREAD)
        // Leave DTR/RTS alone on close: dropping them can reset the board.
        settings.c_cflag &= ~tcflag_t(HUPCL)
        cfsetspeed(&settings, speed_t(baud))
        tcsetattr(fd, TCSANOW, &settings)

        descriptor = fd
        source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [source] in
            var buffer = [UInt8](repeating: 0, count: 4096)
            let count = Darwin.read(fd, &buffer, buffer.count)
            if count > 0 {
                onData(Data(buffer[0..<count]))
            } else if count == 0 || (errno != EAGAIN && errno != EINTR) {
                source.cancel()
                onDisconnect()
            }
        }
        source.setCancelHandler { [closed] in
            _ = ioctl(fd, TIOCNXCL)
            Darwin.close(fd)
            closed.signal()
        }
        source.resume()
    }

    public func send(_ text: String) {
        let bytes = Array(text.utf8)
        queue.async { [source, descriptor] in
            guard !source.isCancelled else { return }
            _ = bytes.withUnsafeBytes { Darwin.write(descriptor, $0.baseAddress, $0.count) }
        }
    }

    /// Returns once the port is really closed, so esptool can open it right away.
    /// Do not call from `onData` or `onDisconnect`.
    public func close() {
        source.cancel()
        closed.wait()
        closed.signal()
    }

    deinit { source.cancel() }
}
