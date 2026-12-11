//
//  LogoService.swift
//  Tenra
//
//  Central logo service using waterfall provider chain
//

import Foundation
import UIKit

/// Central logo service with waterfall provider chain.
/// Chain: jsDelivr → LogoDev by name (merchant keys only) → LogoDev → GoogleFavicon → Lettermark
final class LogoService {
    static let shared = LogoService()

    private let memoryCache = NSCache<NSString, UIImage>()
    private let diskCache = LogoDiskCache.shared

    // LogoService is NOT @Observable — no @ObservationIgnored needed
    private let providers: [any LogoProvider] = [
        JsDelivrLogoProvider(),
        LogoDevNameProvider(),
        LogoDevProvider(),
        GoogleFaviconProvider(),
        LettermarkProvider(),
    ]

    private init() {
        memoryCache.countLimit = 200
        memoryCache.totalCostLimit = 50 * 1024 * 1024 // 50 MB

        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.memoryCache.removeAllObjects()
        }
    }

    /// A logo found outside the chain (MerchantLogoResolver's lookup by name), kept under its
    /// key in memory and on disk: the rows the lookup refreshes find it at once, before the
    /// disk write ends, instead of asking for it again.
    @MainActor
    func remember(_ image: UIImage, for key: String) {
        memoryCache.setObject(image, forKey: key as NSString)
        diskCache.save(image, for: key)
    }

    /// A brand logo already in memory, without loading it: for text that is drawn at once (a
    /// merchant's or an account's capsule in Ten's reply, AssistantInlineTokens).
    @MainActor
    func cachedLogo(brandName: String) -> UIImage? {
        let name = brandName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let key = UserLogoStore.isPhotoKey(name) ? name : ServiceLogoRegistry.resolveDomain(from: name)
        return memoryCache.object(forKey: key as NSString)
    }

    /// Loads a brand logo through the provider chain.
    /// Resolves brandName to domain before cache/fetch.
    /// Never throws — LettermarkProvider always succeeds.
    @MainActor
    func logoImage(brandName: String) async -> UIImage? {
        let normalizedName = brandName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedName.isEmpty else { return nil }

        // The person's own picture (UserLogoStore): its file, never the network or a
        // lettermark for "photo:…".
        if UserLogoStore.isPhotoKey(normalizedName) {
            let key = normalizedName as NSString
            if let cached = memoryCache.object(forKey: key) { return cached }
            let image = await Task.detached(priority: .userInitiated) {
                UserLogoStore.image(forKey: normalizedName)
            }.value
            if let image { memoryCache.setObject(image, forKey: key) }
            return image
        }

        let domain = ServiceLogoRegistry.resolveDomain(from: normalizedName)
        let cacheKey = domain as NSString

        // 1. Memory cache
        if let cached = memoryCache.object(forKey: cacheKey) {
            return cached
        }

        // 2. Disk cache — the read and decode happen off the main actor.
        if let diskImage = await diskCache.load(for: domain) {
            memoryCache.setObject(diskImage, forKey: cacheKey)
            return diskImage
        }

        // 3. Provider chain
        if let result = await LogoProviderChain.fetch(
            domain: domain,
            size: 128,
            providers: providers
        ) {
            memoryCache.setObject(result.image, forKey: cacheKey)
            // Only cache real logos to disk, NOT lettermarks.
            // Lettermarks are generated fallbacks — if a real logo becomes
            // available later (added to the assets repo), we want to find it.
            if result.shouldCacheToDisk {
                diskCache.save(result.image, for: domain)
            }
            return result.image
        }

        return nil
    }

    /// Prefetch logos for a list of brand names.
    nonisolated func prefetch(brandNames: [String]) {
        Task { @MainActor in
            await withTaskGroup(of: Void.self) { group in
                for brandName in brandNames {
                    group.addTask { @MainActor in
                        _ = await LogoService.shared.logoImage(brandName: brandName)
                    }
                }
            }
        }
    }

    /// Check if a logo is cached (memory or disk).
    @MainActor
    func isCached(brandName: String) async -> Bool {
        let normalizedName = brandName.trimmingCharacters(in: .whitespacesAndNewlines)
        let domain = ServiceLogoRegistry.resolveDomain(from: normalizedName)

        if memoryCache.object(forKey: domain as NSString) != nil {
            return true
        }

        return await diskCache.exists(for: domain)
    }
}
