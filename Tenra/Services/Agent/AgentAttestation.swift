//
//  AgentAttestation.swift
//  Tenra
//
//  App Attest for the assistant (server/assistant/src/appattest.ts): proof for the server that
//  a request comes from this app on a real Apple device. It is what lets people without Pro use
//  the cloud brain, their free quota being counted per attested key.
//
//  Once per install: a Secure Enclave key (DCAppAttestService), a challenge from the server,
//  Apple's attestation of the key for that challenge, POST /v1/attest. Then every request body
//  is signed (an assertion) and sent in x-tenra-key / x-tenra-assertion. The key id lives in
//  UserDefaults: App Attest keys do not survive a reinstall, and neither do defaults.
//
//  Apple's service can fail in passing or keep silent for a minute (on 2026-12-31 the first question
//  on a fresh install waited 62 seconds for `unknownSystemFailure`), so a registration waits for it
//  `patience` at most and tries once more by itself before the person sees an error.
//

import CryptoKit
import DeviceCheck
import Foundation

/// What `AgentAttestation` asks of App Attest; the tests pass their own.
nonisolated protocol AppAttestKeys: Sendable {
    func generateKey() async throws -> String
    func attestKey(_ keyId: String, clientDataHash: Data) async throws -> Data
    func generateAssertion(_ keyId: String, clientDataHash: Data) async throws -> Data
}

nonisolated struct DeviceAppAttestKeys: AppAttestKeys {
    func generateKey() async throws -> String {
        guard AgentAttestation.isSupported else { throw AgentServerError.attestation(reason: "unsupported") }
        return try await DCAppAttestService.shared.generateKey()
    }

    func attestKey(_ keyId: String, clientDataHash: Data) async throws -> Data {
        try await DCAppAttestService.shared.attestKey(keyId, clientDataHash: clientDataHash)
    }

    func generateAssertion(_ keyId: String, clientDataHash: Data) async throws -> Data {
        try await DCAppAttestService.shared.generateAssertion(keyId, clientDataHash: clientDataHash)
    }
}

actor AgentAttestation {
    nonisolated static let keyIdDefaultsKey = "assistant.appAttestKeyId"

    private let baseURL: URL
    private let session: URLSession
    private let defaults: UserDefaults
    private let keys: any AppAttestKeys
    /// How long one attestation waits for Apple's service.
    private let patience: Duration
    private var registering: Task<String, Error>?

    init(
        baseURL: URL,
        session: URLSession = .shared,
        defaults: UserDefaults = .standard,
        keys: any AppAttestKeys = DeviceAppAttestKeys(),
        patience: Duration = .seconds(20)
    ) {
        self.baseURL = baseURL
        self.session = session
        self.defaults = defaults
        self.keys = keys
        self.patience = patience
    }

    /// False in the Simulator and on devices without the Secure Enclave support App Attest needs.
    nonisolated static var isSupported: Bool { DCAppAttestService.shared.isSupported }

    /// The headers that prove `body` comes from this app on this device.
    func headers(for body: Data) async throws -> [String: String] {
        let keyId = try await registeredKey()
        do {
            let assertion = try await keys.generateAssertion(keyId, clientDataHash: Data(SHA256.hash(data: body)))
            return ["x-tenra-key": keyId, "x-tenra-assertion": assertion.base64EncodedString()]
        } catch let error as DCError where error.code == .invalidKey {
            // The key is gone (a restored backup, a reset Secure Enclave): make a new one.
            reset()
            let fresh = try await registeredKey()
            let assertion = try await keys.generateAssertion(fresh, clientDataHash: Data(SHA256.hash(data: body)))
            return ["x-tenra-key": fresh, "x-tenra-assertion": assertion.base64EncodedString()]
        }
    }

    /// Forgets the key, so the next request registers a new one (the server did not know it).
    func reset() {
        defaults.removeObject(forKey: Self.keyIdDefaultsKey)
    }

    private func registeredKey() async throws -> String {
        if let keyId = defaults.string(forKey: Self.keyIdDefaultsKey) { return keyId }
        if let registering { return try await registering.value }
        let task = Task { try await self.register() }
        registering = task
        defer { registering = nil }
        let keyId = try await task.value
        defaults.set(keyId, forKey: Self.keyIdDefaultsKey)
        return keyId
    }

    /// A new key, known to the server. Apple's service failing in passing gets one more try with a
    /// new key and a new challenge; the second failure is the person's to retry.
    private func register() async throws -> String {
        do {
            return try await registerNewKey()
        } catch let error as DCError where error.code == .unknownSystemFailure {
            return try await registerNewKey()
        }
    }

    private func registerNewKey() async throws -> String {
        let keyId = try await keys.generateKey()
        let challenge = try await fetchChallenge()
        let attestation = try await attest(keyId, clientDataHash: Data(SHA256.hash(data: Data(challenge.utf8))))

        var request = URLRequest(url: baseURL.appending(path: "v1/attest"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(Registration(keyId: keyId, attestation: attestation.base64EncodedString(), challenge: challenge))
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw AgentServerError.from(status: status, body: data) }
        return keyId
    }

    /// Apple asks to try `serverUnavailable` again with the same key and hash: new keys spoil the
    /// device's risk metric.
    private func attest(_ keyId: String, clientDataHash: Data) async throws -> Data {
        let keys = self.keys
        do {
            return try await Self.within(patience) { try await keys.attestKey(keyId, clientDataHash: clientDataHash) }
        } catch let error as DCError where error.code == .serverUnavailable {
            return try await Self.within(patience) { try await keys.attestKey(keyId, clientDataHash: clientDataHash) }
        }
    }

    /// The result of `work`, or `unknownSystemFailure` once `limit` is over: the framework's call
    /// does not stop when its task is cancelled, so it is left behind, not waited for.
    private nonisolated static func within(_ limit: Duration, _ work: @escaping @Sendable () async throws -> Data) async throws -> Data {
        let (results, continuation) = AsyncThrowingStream<Data, any Error>.makeStream()
        let call = Task {
            do {
                continuation.yield(try await work())
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        let timer = Task {
            try? await Task.sleep(for: limit)
            continuation.finish(throwing: DCError(.unknownSystemFailure))
        }
        defer {
            call.cancel()
            timer.cancel()
        }
        for try await result in results { return result }
        throw CancellationError()
    }

    private func fetchChallenge() async throws -> String {
        let (data, response) = try await session.data(from: baseURL.appending(path: "v1/attest/challenge"))
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw AgentServerError.from(status: status, body: data) }
        return try JSONDecoder().decode(Challenge.self, from: data).challenge
    }

    private nonisolated struct Registration: Encodable {
        let keyId: String
        let attestation: String
        let challenge: String
    }

    private nonisolated struct Challenge: Decodable {
        let challenge: String
    }
}
