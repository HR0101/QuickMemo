import Darwin
import Foundation

/// 外部コマンドをシェルを介さず実行し，制限時間を超えたら終了させる．
public enum ProcessRunner {
    public struct Output: Sendable {
        public let exitCode: Int32
        public let standardOutput: Data

        public var succeeded: Bool { exitCode == 0 }
    }

    /// SIGTERM を送ってから SIGKILL へ切り替えるまでの猶予（秒）．
    private static let terminationGrace: TimeInterval = 0.5

    private final class OutputBox: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()

        func store(_ newData: Data) {
            lock.lock()
            defer { lock.unlock() }
            data = newData
        }

        func load() -> Data {
            lock.lock()
            defer { lock.unlock() }
            return data
        }
    }

    /// 起動の失敗または時間切れの場合は nil を返す．
    /// - Parameter environment: 引き継ぐ環境変数．
    public static func run(
        executablePath: String,
        arguments: [String],
        environment: [String: String] = ProcessInfo.processInfo.environment,
        extraEnvironment: [String: String] = [:],
        standardInput: String? = nil,
        timeout: TimeInterval
    ) -> Output? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments
        process.environment = environment.merging(extraEnvironment) { _, new in new }
        process.standardError = FileHandle.nullDevice

        let outputPipe = Pipe()
        process.standardOutput = outputPipe

        let inputPipe = standardInput.map { _ in Pipe() }
        if let inputPipe {
            // 相手が先に終了しても SIGPIPE でアプリが落ちないようにする．
            _ = fcntl(inputPipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
            process.standardInput = inputPipe
        } else {
            process.standardInput = FileHandle.nullDevice
        }

        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }

        do {
            try process.run()
        } catch {
            return nil
        }

        // パイプの容量を超える入出力で止まらないよう，読み書きは待機と並行して行う．
        if let inputPipe, let standardInput {
            let writer = inputPipe.fileHandleForWriting
            DispatchQueue.global(qos: .userInitiated).async {
                try? writer.write(contentsOf: Data(standardInput.utf8))
                try? writer.close()
            }
        }
        let output = OutputBox()
        let readFinished = DispatchSemaphore(value: 0)
        let reader = outputPipe.fileHandleForReading
        DispatchQueue.global(qos: .userInitiated).async {
            output.store((try? reader.readToEnd()) ?? Data())
            readFinished.signal()
        }

        let deadline = DispatchTime.now() + timeout
        guard exited.wait(timeout: deadline) == .success else {
            process.terminate()
            if exited.wait(timeout: .now() + terminationGrace) == .timedOut {
                kill(process.processIdentifier, SIGKILL)
            }
            return nil
        }
        guard readFinished.wait(timeout: deadline) == .success else { return nil }
        return Output(exitCode: process.terminationStatus, standardOutput: output.load())
    }
}
