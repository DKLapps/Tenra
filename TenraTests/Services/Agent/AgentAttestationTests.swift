//
//  AgentAttestationTests.swift
//  TenraTests
//
//  The registration of the App Attest key when Apple's service fails or keeps silent: one more try
//  by itself, then the error. The service is a double; Tenra's server answers from `AttestServer`.
//

import DeviceCheck
import Foundation
import Testing
@testable import Tenra

@Suite(.serialized)
struct AgentAttestationTests {
    @Test func aFailureInPassingIsTriedAgainWithANewKey() async throws {
        let keys = KeysDouble([.fail(.unknownSystemFailure), .answer])
        let headers = try await attestation(keys).headers(for: Data("body".utf8))
        #expect(headers["x-tenra-key"] == "key2")
        #expect(await keys.attested == ["key1", "key2"])
    }

    @Test func anUnavailableServiceIsAskedAgainWithTheSameKey() async throws {
        let keys = KeysDouble([.fail(.serverUnavailable), .answer])
        let headers = try await attestation(keys).headers(for: Data("body".utf8))
        #expect(headers["x-tenra-key"] == "key1")
        #expect(await keys.attested == ["key1", "key1"])
    }

    @Test func aSilentServiceIsNotWaitedFor() async throws {
        let keys = KeysDouble([.silence, .answer])
        let started = ContinuousClock.now
        let headers = try await attestation(keys, patience: .milliseconds(200)).headers(for: Data("body".utf8))
        #expect(headers["x-tenra-key"] == "key2")
        #expect(ContinuousClock.now - started < .seconds(20))
    }

    @Test func theSecondFailureIsThePersonsToRetry() async throws {
        let keys = KeysDouble([.fail(.unknownSystemFailure), .fail(.unknownSystemFailure), .answer])
        let attestation = attestation(keys)
        await #expect(throws: DCError.self) { try await attestation.headers(for: Data("body".utf8)) }
        // "Try again" in the chat registers from the start, and nothing failed was kept.
        let headers = try await attestation.headers(for: Data("body".utf8))
        #expect(headers["x-tenra-key"] == "key3")
    }

    private func attestation(_ keys: KeysDouble, patience: Duration = .seconds(20)) -> AgentAttestation {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [AttestServer.self]
        let suite = "AgentAttestationTests"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return AgentAttestation(
            baseURL: URL(string: "https://ten.invalid")!,
            session: URLSession(configuration: configuration),
            defaults: defaults,
            keys: keys,
            patience: patience
        )
    }
}

private actor KeysDouble: AppAttestKeys {
    enum Step {
        case answer
        case fail(DCError.Code)
        case silence
    }

    private var steps: [Step]
    private var made = 0
    private(set) var attested: [String] = []

    init(_ steps: [Step]) { self.steps = steps }

    func generateKey() async throws -> String {
        made += 1
        return "key\(made)"
    }

    func attestKey(_ keyId: String, clientDataHash: Data) async throws -> Data {
        attested.append(keyId)
        switch steps.removeFirst() {
        case .answer: return Data("attestation".utf8)
        case .fail(let code): throw DCError(code)
        case .silence:
            try await Task.sleep(for: .seconds(60))
            return Data()
        }
    }

    func generateAssertion(_ keyId: String, clientDataHash: Data) async throws -> Data {
        Data("assertion".utf8)
    }
}

/// Tenra's server for the two App Attest routes.
private final class AttestServer: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"challenge":"abc"}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
