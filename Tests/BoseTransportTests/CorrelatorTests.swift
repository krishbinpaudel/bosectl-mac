import BMAP
import Foundation
import Testing
@testable import BoseTransport

private func get(_ fblock: UInt8, _ function: UInt8, payload: [UInt8] = [],
                 deadline: Duration = .seconds(1)) -> BMAPRequest {
    BMAPRequest(packet: BMAPPacket(address: .init(fblock, function), op: .get, payload: payload),
                deadline: deadline)
}

private func makeCorrelator(_ channel: FakeByteChannel) async -> RequestCorrelator {
    let correlator = RequestCorrelator(channel: channel)
    await correlator.start()
    return correlator
}

@Suite struct CorrelatorTests {
    @Test func completesOnMatchingStatus() async throws {
        let channel = FakeByteChannel { request in [.status(request.address.fblock, request.address.function, [80])] }
        let correlator = await makeCorrelator(channel)
        let response = try await correlator.send(get(2, 2))
        #expect(response.reply?.payload == [80])
        #expect(await channel.writes.map(\.address) == [.init(2, 2)])
    }

    @Test func deviceErrorIsTyped() async {
        let channel = FakeByteChannel { _ in [BMAPPacket(address: .init(1, 11), op: .error, payload: [4])] }
        let correlator = await makeCorrelator(channel)
        await #expect(throws: TransportError.device(.unsupportedFunction, .init(1, 11))) {
            try await correlator.send(get(1, 11))
        }
    }

    @Test func unmatchedPacketBecomesNotification() async throws {
        let channel = FakeByteChannel { request in
            [.status(2, 2, [55]), .status(request.address.fblock, request.address.function, [1])]
        }
        let correlator = await makeCorrelator(channel)
        var iterator = correlator.notifications.makeAsyncIterator()
        let response = try await correlator.send(get(4, 5))
        #expect(response.reply?.address == .init(4, 5))
        #expect(response.reply?.payload == [1])
        let note = await iterator.next()
        #expect(note == .status(2, 2, [55]))
    }

    @Test func processingExtendsDeadline() async throws {
        let channel = FakeByteChannel()
        let correlator = await makeCorrelator(channel)
        let injector = Task {
            try await Task.sleep(for: .milliseconds(150))
            await channel.inject(BMAPPacket(address: .init(4, 1), op: .processing))
            try await Task.sleep(for: .milliseconds(150))
            await channel.inject(BMAPPacket(address: .init(4, 1), op: .result))
        }
        let request = BMAPRequest(packet: BMAPPacket(address: .init(4, 1), op: .start),
                                  deadline: .milliseconds(200))
        let response = try await correlator.send(request)
        #expect(response.reply?.op == .result)
        try await injector.value
    }

    @Test func processingExtensionIsCapped() async {
        let channel = FakeByteChannel()
        let correlator = await makeCorrelator(channel)
        let pinger = Task {
            for _ in 0..<20 {
                try await Task.sleep(for: .milliseconds(40))
                await channel.inject(BMAPPacket(address: .init(4, 1), op: .processing))
            }
        }
        defer { pinger.cancel() }
        let started = ContinuousClock.now
        let request = BMAPRequest(packet: BMAPPacket(address: .init(4, 1), op: .start),
                                  deadline: .milliseconds(100))
        await #expect(throws: TransportError.timeout(.init(4, 1))) { try await correlator.send(request) }
        #expect(ContinuousClock.now - started < .milliseconds(450))
    }

    @Test func timesOutWithAddress() async {
        let correlator = await makeCorrelator(FakeByteChannel())
        await #expect(throws: TransportError.timeout(.init(2, 2))) {
            try await correlator.send(get(2, 2, deadline: .milliseconds(100)))
        }
    }

    @Test func requestsSerializeInOrder() async throws {
        let channel = FakeByteChannel()
        let correlator = await makeCorrelator(channel)
        // Reply only to the most recent write, and only after a delay, so a
        // second request written before the first completes would be visible.
        await channel.setResponder { _ in [] }
        let replier = Task {
            var answered = 0
            while answered < 10 {
                try await Task.sleep(for: .milliseconds(5))
                let writes = await channel.writes
                if writes.count > answered {
                    #expect(writes.count == answered + 1, "two requests in flight")
                    await channel.inject(.status(1, 7, writes[answered].payload))
                    answered += 1
                }
            }
        }
        try await withThrowingTaskGroup(of: Void.self) { group in
            for value in 0..<10 {
                group.addTask {
                    let request = BMAPRequest(
                        packet: BMAPPacket(address: .init(1, 7), op: .setGet, payload: [UInt8(value)]))
                    _ = try await correlator.send(request)
                }
                // Stagger submission so submission order is well defined.
                try await Task.sleep(for: .milliseconds(1))
            }
            try await group.waitForAll()
        }
        try await replier.value
        #expect(await channel.writes.map { $0.payload[0] } == Array(0..<10))
    }

    @Test func acceptedCompletesOnProcessing() async throws {
        // A 0x4083 answers CONNECT (4.1 START) with `processing` and nothing more.
        let channel = FakeByteChannel { _ in [BMAPPacket(address: .init(4, 1), op: .processing, payload: [1, 2])] }
        let correlator = await makeCorrelator(channel)
        let request = BMAPRequest(packet: BMAPPacket(address: .init(4, 1), op: .start), completion: .accepted,
                                  deadline: .milliseconds(500))
        let started = ContinuousClock.now
        let response = try await correlator.send(request)
        #expect(response.reply?.op == .processing)
        #expect(ContinuousClock.now - started < .milliseconds(200))
    }

    @Test func acceptedStillSurfacesErrors() async {
        let channel = FakeByteChannel { _ in [BMAPPacket(address: .init(4, 1), op: .error, payload: [13])] }
        let correlator = await makeCorrelator(channel)
        let request = BMAPRequest(packet: BMAPPacket(address: .init(4, 1), op: .start), completion: .accepted)
        await #expect(throws: TransportError.device(.other(13), .init(4, 1))) { try await correlator.send(request) }
    }

    @Test func noReplyCompletesAfterWrite() async throws {
        let channel = FakeByteChannel()
        let correlator = await makeCorrelator(channel)
        let request = BMAPRequest(packet: BMAPPacket(address: .init(4, 2), op: .start, payload: [1, 2, 3, 4, 5, 6]),
                                  completion: .noReply)
        let response = try await correlator.send(request)
        #expect(response.reply == nil)
        #expect(response.collected.isEmpty)
        #expect(await channel.writes.count == 1)
    }

    @Test func collectGathersUntilTerminal() async throws {
        let channel = FakeByteChannel { _ in
            [.status(31, 6, [0]), .status(31, 6, [1]), .status(31, 6, [2]),
             BMAPPacket(address: .init(31, 1), op: .result)]
        }
        let correlator = await makeCorrelator(channel)
        let request = BMAPRequest(packet: BMAPPacket(address: .init(31, 1), op: .start),
                                  completion: .collect([.init(31, 6)]))
        let response = try await correlator.send(request)
        #expect(response.collected.map(\.payload) == [[0], [1], [2]])
        #expect(response.reply?.op == .result)
    }

    @Test func collectReturnsPartialOnDeadline() async throws {
        let channel = FakeByteChannel { _ in [.status(31, 6, [0]), .status(31, 6, [1])] }
        let correlator = await makeCorrelator(channel)
        let request = BMAPRequest(packet: BMAPPacket(address: .init(31, 1), op: .start),
                                  completion: .collect([.init(31, 6)]), deadline: .milliseconds(200))
        let response = try await correlator.send(request)
        #expect(response.collected.count == 2)
        #expect(response.reply == nil)
    }

    @Test func linkClosedFailsAllPending() async throws {
        let channel = FakeByteChannel()
        let correlator = await makeCorrelator(channel)
        let started = ContinuousClock.now
        let tasks = (0..<3).map { index in
            Task { try await correlator.send(get(2, UInt8(index), deadline: .seconds(5))) }
        }
        try await Task.sleep(for: .milliseconds(20))
        await channel.closeRemotely("out of range")
        for task in tasks {
            await #expect(throws: TransportError.linkClosed("out of range")) { try await task.value }
        }
        #expect(ContinuousClock.now - started < .milliseconds(200))
        var closed = correlator.closed.makeAsyncIterator()
        #expect(await closed.next() == "out of range")
        await #expect(throws: TransportError.linkClosed("out of range")) {
            try await correlator.send(get(2, 2))
        }
    }

    @Test func cancellationFreesQueue() async throws {
        let channel = FakeByteChannel()
        let correlator = await makeCorrelator(channel)
        let stuck = Task { try await correlator.send(get(2, 2, deadline: .seconds(10))) }
        try await Task.sleep(for: .milliseconds(20))
        await channel.setResponder { request in [.status(request.address.fblock, request.address.function, [9])] }
        let next = Task { try await correlator.send(get(2, 3)) }
        try await Task.sleep(for: .milliseconds(20))
        stuck.cancel()
        let response = try await next.value
        #expect(response.reply?.payload == [9])
        await #expect(throws: TransportError.self) { try await stuck.value }
    }

    @Test func writeFailureIsReportedAndQueueContinues() async throws {
        let channel = FakeByteChannel()
        await channel.failWrites(with: .writeFailed(-1))
        let correlator = await makeCorrelator(channel)
        await #expect(throws: TransportError.writeFailed(-1)) { try await correlator.send(get(2, 2)) }
        await channel.failWrites(with: nil)
        await channel.setResponder { _ in [.status(2, 2, [1])] }
        #expect(try await correlator.send(get(2, 2)).reply?.payload == [1])
    }
}
