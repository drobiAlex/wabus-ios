import Foundation
import os

enum ConnectionState: Sendable {
    case disconnected
    case connecting
    case connected
}

actor WebSocketService {
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "WaBus", category: "WebSocket")

    private var task: URLSessionWebSocketTask?
    private let session = URLSession(configuration: .default)
    private var subscribedTiles: Set<String> = []
    private var pingTask: Task<Void, Never>?
    private var receiveTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var watchdogTask: Task<Void, Never>?
    private var reconnectDelay: TimeInterval = 2.0
    private var intentionalDisconnect = false

    /// Incremented on every connection attempt so callbacks from an old connection can be ignored.
    private var generation = 0
    private var hasReceivedFirstMessage = false
    private var lastMessageAt: Date?
    private let watchdogTimeout: TimeInterval = 60
    private let watchdogInterval: TimeInterval = 10

    private var messageContinuation: AsyncStream<WSInboundMessage>.Continuation?
    private(set) var messageStream: AsyncStream<WSInboundMessage>

    private var stateContinuation: AsyncStream<ConnectionState>.Continuation?
    private(set) var stateStream: AsyncStream<ConnectionState>

    init() {
        var msgCont: AsyncStream<WSInboundMessage>.Continuation?
        messageStream = AsyncStream { msgCont = $0 }
        messageContinuation = msgCont

        var stCont: AsyncStream<ConnectionState>.Continuation?
        stateStream = AsyncStream { stCont = $0 }
        stateContinuation = stCont
    }

    func connect() {
        intentionalDisconnect = false
        reconnectDelay = 2.0
        doConnect()
    }

    /// Tears down any current connection or pending reconnect and connects again right away.
    /// Safe to call in any state; the previous connection is always cancelled first,
    /// so two connections never run in parallel.
    func forceReconnect() {
        logger.info("Force reconnect requested")
        intentionalDisconnect = false
        reconnectDelay = 2.0
        doConnect()
    }

    func disconnect() {
        intentionalDisconnect = true
        cleanup()
        stateContinuation?.yield(.disconnected)
    }

    func updateSubscriptions(tileIds: Set<String>) {
        let toSubscribe = tileIds.subtracting(subscribedTiles)
        let toUnsubscribe = subscribedTiles.subtracting(tileIds)

        if !toSubscribe.isEmpty {
            let msg = WSSubscribe(tileIds: Array(toSubscribe))
            send(msg)
        }
        if !toUnsubscribe.isEmpty {
            let msg = WSUnsubscribe(tileIds: Array(toUnsubscribe))
            send(msg)
        }
        if !toSubscribe.isEmpty || !toUnsubscribe.isEmpty {
            logger.info("Tiles subscribed: \(toSubscribe.count), unsubscribed: \(toUnsubscribe.count), total: \(tileIds.count)")
        }
        subscribedTiles = tileIds
    }

    // MARK: - Private

    private func doConnect() {
        cleanup()
        generation += 1
        let gen = generation
        hasReceivedFirstMessage = false
        lastMessageAt = Date()
        stateContinuation?.yield(.connecting)

        let url = AppConfig.wsURL
        logger.info("Connecting to \(url.absoluteString, privacy: .public)")

        let request = URLRequest(url: url)
        let wsTask = session.webSocketTask(with: request)
        self.task = wsTask
        wsTask.resume()

        // Stay in .connecting until the first inbound message proves the connection works.
        if !subscribedTiles.isEmpty {
            let msg = WSSubscribe(tileIds: Array(subscribedTiles))
            send(msg)
            logger.info("Re-subscribing \(self.subscribedTiles.count) tiles")
        }

        startReceiveLoop(task: wsTask, generation: gen)
        startPingLoop(generation: gen)
        startWatchdog(generation: gen)
    }

    private func startReceiveLoop(task wsTask: URLSessionWebSocketTask, generation gen: Int) {
        receiveTask = Task {
            while !Task.isCancelled {
                do {
                    let message = try await wsTask.receive()
                    guard gen == generation else { return }
                    handleInbound(message)
                } catch {
                    guard !Task.isCancelled, gen == generation else { return }
                    logger.error("Receive failed: \(error.localizedDescription, privacy: .public)")
                    handleDisconnect()
                    return
                }
            }
        }
    }

    private func handleInbound(_ message: URLSessionWebSocketTask.Message) {
        markMessageReceived()

        let data: Data?
        switch message {
        case .string(let text):
            data = text.data(using: .utf8)
        case .data(let raw):
            data = raw
        @unknown default:
            data = nil
        }
        guard let data else { return }

        do {
            let parsed = try WSInboundMessage.parse(data: data)
            messageContinuation?.yield(parsed)
        } catch {
            logger.error("Failed to decode message (\(data.count) bytes): \(String(describing: error), privacy: .public)")
        }
    }

    private func markMessageReceived() {
        lastMessageAt = Date()
        if !hasReceivedFirstMessage {
            hasReceivedFirstMessage = true
            reconnectDelay = 2.0
            logger.info("Connection established (first message received)")
            stateContinuation?.yield(.connected)
        }
    }

    private func startPingLoop(generation gen: Int) {
        pingTask = Task {
            while !Task.isCancelled {
                guard gen == generation else { return }
                // First ping goes out immediately so an idle connection (no tiles yet) still gets a reply.
                send(WSPing())
                try? await Task.sleep(for: .seconds(25))
            }
        }
    }

    private func startWatchdog(generation gen: Int) {
        watchdogTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(watchdogInterval))
                guard !Task.isCancelled, gen == generation else { return }
                guard let last = lastMessageAt else { continue }
                let silence = Date().timeIntervalSince(last)
                if silence > watchdogTimeout {
                    logger.warning("Watchdog timeout: no message for \(Int(silence))s, reconnecting")
                    handleDisconnect()
                    return
                }
            }
        }
    }

    private func handleDisconnect() {
        cleanup()
        stateContinuation?.yield(.disconnected)

        guard !intentionalDisconnect else { return }

        let delay = reconnectDelay
        logger.info("Reconnecting in \(Int(delay))s")
        reconnectTask = Task {
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, !intentionalDisconnect else { return }
            reconnectDelay = min(reconnectDelay * 2, 30.0)
            doConnect()
        }
    }

    private func cleanup() {
        receiveTask?.cancel()
        receiveTask = nil
        pingTask?.cancel()
        pingTask = nil
        watchdogTask?.cancel()
        watchdogTask = nil
        reconnectTask?.cancel()
        reconnectTask = nil
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
    }

    private func send<T: Encodable>(_ message: T) {
        guard let data = try? AppConfig.jsonEncoder.encode(message),
              let text = String(data: data, encoding: .utf8) else { return }
        task?.send(.string(text)) { [logger] error in
            if let error {
                logger.error("Send failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
