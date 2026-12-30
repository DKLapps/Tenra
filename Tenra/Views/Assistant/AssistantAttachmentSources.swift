//
//  AssistantAttachmentSources.swift
//  Tenra
//
//  Where an attachment comes from (docs/domains/assistant.md §7): the paperclip's menu
//  (`AssistantAttachmentMenu`) picks a source, and this modifier presents it and reads what was
//  picked with the import pipelines (docs/domains/import.md), on the phone:
//  - a receipt from the camera scanner or from photos: VisionDocumentExtractor, then
//    ReceiptInterpreter;
//  - a PDF statement: DocumentImportService, then StatementReviewPreparer;
//  - a CSV file: the CSV import flow as it is (preview, column mapping, result), with no card;
//    Tenra Pro, as Settings › Data and backups › Import a statement is.
//  A file opened in Tenra from another app (AppCoordinator.pendingAttachment) is read the same
//  way; onboarding's "Read a bank statement" (pendingStatementPick) opens the file picker. Statements hold names, account numbers and balances: the copy read here is deleted once
//  read.
//

import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum AssistantAttachmentSource: Equatable {
    case scanner
    case photos
    case file
}

/// The paperclip: a menu of sources.
struct AssistantAttachmentMenu: View {
    let onPick: (AssistantAttachmentSource) -> Void

    var body: some View {
        Menu {
            Button(String(localized: "assistant.attach.scan"), symbol: "doc.viewfinder") { onPick(.scanner) }
            Button(String(localized: "assistant.attach.photo"), symbol: "photo") { onPick(.photos) }
            Button(String(localized: "assistant.attach.file"), symbol: "doc.text") { onPick(.file) }
        } label: {
            MessageComposerAccessory(systemImage: "paperclip")
        }
        .accessibilityLabel(String(localized: "assistant.attach"))
    }
}

extension View {
    /// Presents the picked source and reads the attachment. `reading` is on while it reads;
    /// `progress` follows a statement's pages (0...1), for Ten's light (`.working(progress:)`).
    /// - Parameter takesHandedOverFiles: this page also reads a file opened in Tenra from another
    ///   app (the assistant's home; a chat leaves it to the home).
    func assistantAttachmentSources(
        source: Binding<AssistantAttachmentSource?>,
        reading: Binding<Bool>,
        progress: Binding<Double?>,
        takesHandedOverFiles: Bool,
        onRead: @escaping (AgentAttachment, AgentAttachmentSummary) -> Void,
        onFailure: @escaping (String) -> Void
    ) -> some View {
        modifier(AssistantAttachmentSources(
            source: source,
            reading: reading,
            progress: progress,
            takesHandedOverFiles: takesHandedOverFiles,
            onRead: onRead,
            onFailure: onFailure
        ))
    }
}

private struct AssistantAttachmentSources: ViewModifier {
    @Binding var source: AssistantAttachmentSource?
    @Binding var reading: Bool
    @Binding var progress: Double?
    let takesHandedOverFiles: Bool
    let onRead: (AgentAttachment, AgentAttachmentSummary) -> Void
    let onFailure: (String) -> Void

    @Environment(AppCoordinator.self) private var coordinator
    @Environment(PremiumManager.self) private var premium
    @State private var photo: PhotosPickerItem?
    /// A CSV waiting on the paywall.
    @State private var csvAwaitingPro: URL?
    @State private var showingPaywall = false
    /// The CSV flow; replaced by a wired one when a CSV is picked.
    @State private var csvFlow = ImportFlowCoordinator(transactionsViewModel: nil, categoriesViewModel: nil, accountsViewModel: nil)

    func body(content: Content) -> some View {
        ImportFlowSheetsContainer(flowCoordinator: csvFlow, onCancel: { csvFlow.cancel() }) {
            content
        }
        .fullScreenCover(isPresented: presenting(.scanner)) {
            DocumentScannerView(
                onScan: { images in
                    source = nil
                    read { try await receipt(from: images) }
                },
                onCancel: { source = nil }
            )
            .ignoresSafeArea()
        }
        .photosPicker(isPresented: presenting(.photos), selection: $photo, matching: .images)
        .onChange(of: photo) { _, item in
            guard let item else { return }
            photo = nil
            read {
                guard let data = try await item.loadTransferable(type: Data.self),
                      let image = UIImage(data: data).flatMap(Self.upright) else {
                    throw AttachmentReadError.unreadable
                }
                return try await receipt(from: [image])
            }
        }
        .sheet(isPresented: presenting(.file)) {
            DocumentPicker(contentTypes: [.pdf, .commaSeparatedText]) { url in
                source = nil
                openFile(url)
            }
        }
        .onChange(of: coordinator.pendingAttachment, initial: true) { _, url in
            guard takesHandedOverFiles, url != nil, let url = coordinator.consumePendingAttachment() else { return }
            openFile(url)
        }
        // Onboarding's "Read a bank statement": the file picker, as if picked from the paperclip.
        .onChange(of: coordinator.pendingStatementPick, initial: true) { _, wanted in
            guard takesHandedOverFiles, wanted, coordinator.consumePendingStatementPick() else { return }
            source = .file
        }
        .paywallSheet(isPresented: $showingPaywall, source: .importStatement, onUnlocked: {
            guard let url = csvAwaitingPro else { return }
            csvAwaitingPro = nil
            importCSV(url)
        })
        .onChange(of: showingPaywall) { _, shown in
            // Closed without Pro: the copy of the file goes.
            guard !shown, !premium.isPro, let url = csvAwaitingPro else { return }
            csvAwaitingPro = nil
            DocumentImportService.discardCopy(url)
        }
    }

    /// A picked or handed-over file: a CSV into its import flow, a PDF read as a statement.
    private func openFile(_ url: URL) {
        if UTType(filenameExtension: url.pathExtension)?.conforms(to: .commaSeparatedText) == true {
            // The first file is free, then CSV import is Pro.
            guard premium.isPro || FreeUsageStore.shared.importsLeft > 0 else {
                csvAwaitingPro = url
                // Once the file picker's sheet is gone: a sheet asked for while another is
                // closing never shows.
                Task {
                    try? await Task.sleep(for: .milliseconds(500))
                    showingPaywall = true
                }
                return
            }
            importCSV(url)
        } else {
            read {
                defer { DocumentImportService.discardCopy(url) }
                return try await document(from: url)
            }
        }
    }

    private func importCSV(_ url: URL) {
        csvFlow = ImportFlowCoordinator(
            transactionsViewModel: coordinator.transactionsViewModel,
            categoriesViewModel: coordinator.categoriesViewModel,
            accountsViewModel: coordinator.accountsViewModel
        )
        Task {
            await csvFlow.startImport(from: url)
            DocumentImportService.discardCopy(url)
        }
    }

    private func presenting(_ kind: AssistantAttachmentSource) -> Binding<Bool> {
        Binding(
            get: { source == kind },
            set: { if !$0, source == kind { source = nil } }
        )
    }

    private enum AttachmentReadError: Error {
        case unreadable
    }

    /// Runs one reading; a failure becomes a line under the composer. A cancelled scan says
    /// nothing (ReceiptInterpreter's contract).
    private func read(_ work: @escaping () async throws -> (AgentAttachment, AgentAttachmentSummary)?) {
        reading = true
        progress = nil
        Task {
            defer {
                reading = false
                progress = nil
            }
            do {
                if let read = try await work() {
                    onRead(read.0, read.1)
                }
            } catch is CancellationError {
            } catch AttachmentReadError.unreadable {
                onFailure(String(localized: "import.error.noContentRecognized"))
            } catch {
                onFailure(error.localizedDescription)
            }
        }
    }

    private func receipt(from images: [CGImage]) async throws -> (AgentAttachment, AgentAttachmentSummary)? {
        let snapshot = try await VisionDocumentExtractor.extract(images: images)
        let baseCurrency = coordinator.transactionStore.baseCurrency
        guard let draft = try await ReceiptInterpreter.interpret(snapshot: snapshot, defaultCurrency: baseCurrency) else {
            onFailure(String(localized: "import.error.receiptNotRecognized"))
            return nil
        }
        return (.receipt(draft), .receipt(draft, baseCurrency: baseCurrency))
    }

    /// A PDF: a statement, or the receipt of one payment a bank app shared.
    private func document(from url: URL) async throws -> (AgentAttachment, AgentAttachmentSummary)? {
        let baseCurrency = coordinator.transactionStore.baseCurrency
        let report = pageReporter()
        let content = try await DocumentImportService.importDocument(from: url, defaultCurrency: baseCurrency) { page, pages in
            report(page, pages)
        }
        let outcome: ImportOutcome
        switch content {
        case .receipt(let draft):
            return (.receipt(draft), .receipt(draft, baseCurrency: baseCurrency))
        case .statement(let statement):
            outcome = statement
        }
        guard !outcome.statement.transactions.isEmpty else { throw AttachmentReadError.unreadable }
        let review = await StatementReviewPreparer.prepare(
            outcome,
            baseCurrency: baseCurrency,
            transactionsViewModel: coordinator.transactionsViewModel,
            categoriesViewModel: coordinator.categoriesViewModel,
            accountsViewModel: coordinator.accountsViewModel
        )
        let accountName = review.statementAccountId.flatMap { id in coordinator.transactionStore.accounts.first { $0.id == id }?.name }
        return (.statement(review), .statement(review, accountName: accountName))
    }

    /// The pages read so far as `progress`, on the main actor (the importer reports from its own
    /// task). Up to 90%: recognising and sorting the rows comes after the pages.
    private func pageReporter() -> @Sendable (Int, Int) -> Void {
        let progress = $progress
        return { page, pages in
            Task { @MainActor in
                progress.wrappedValue = pages > 0 ? 0.9 * Double(page) / Double(pages) : 0
            }
        }
    }

    /// A photo as Vision reads it: drawn upright (a camera photo keeps its rotation in EXIF,
    /// which `cgImage` ignores).
    private static func upright(_ image: UIImage) -> CGImage? {
        guard image.imageOrientation != .up else { return image.cgImage }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = image.scale
        return UIGraphicsImageRenderer(size: image.size, format: format)
            .image { _ in image.draw(at: .zero) }
            .cgImage
    }
}
