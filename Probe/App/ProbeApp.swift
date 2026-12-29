import SwiftUI
import UIKit

let env = ProcessInfo.processInfo.environment
let variant = env["VARIANT"] ?? "A"
let pageCount = 5

@main struct ProbeApp: App {
    var body: some Scene { WindowGroup { Root() } }
}

struct Root: View {
    @State private var tab = 1
    @State private var path = [1]
    var body: some View {
        TabView(selection: $tab) {
            Tab("Home", systemImage: "house", value: 0) { Text("Home") }
            Tab("Stats", systemImage: "chart.bar", value: 1) {
                NavigationStack(path: $path) {
                    List { NavigationLink("open", value: 1) }
                        .navigationTitle("ROOT")
                        .navigationDestination(for: Int.self) { _ in Detail() }
                }
                .soft()
            }
            Tab("Money", systemImage: "wallet.bifold", value: 2) { Text("Money") }
            Tab("Ten", systemImage: "face.smiling", value: 3, role: .search) { Text("Ten") }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
    }
}

extension View {
    @ViewBuilder func soft() -> some View {
        if #available(iOS 27, *) { scrollEdgeEffectStyle(.soft, for: [.top, .bottom]) } else { self }
    }
}

struct Detail: View {
    @State private var index = 2
    var body: some View {
        Pager(index: $index)
            .background { EdgeOnly().frame(width: 0, height: 0) }
            .navigationTitle("Page \(index)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("hidebar") { hidden.toggle() } }
            }
            .task { await selfDrive() }
            .toolbar(hidden ? .hidden : .automatic, for: .tabBar)
    }
    @State private var hidden = false

    /// STEP=mid|end|next: what a finger would do, so a screenshot needs no UI test runner.
    private func selfDrive() async {
        guard let step = env["STEP"] else { return }
        try? await Task.sleep(for: .seconds(2))
        if step == "next" { withAnimation { index = 3 }; return }
        func all(_ v: UIView) -> [UIScrollView] { ((v as? UIScrollView).map { [$0] } ?? []) + v.subviews.flatMap(all) }
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        let page = windows.flatMap(all).filter { v in
            let x = v.convert(v.bounds, to: nil).midX
            return !(v is UICollectionView) && x > 0 && x < 500 && v.contentSize.height > 600
        }.max { $0.contentSize.height < $1.contentSize.height }
        guard let page else { return }
        let end = page.contentSize.height + page.adjustedContentInset.bottom - page.bounds.height
        page.setContentOffset(CGPoint(x: 0, y: step == "mid" ? 180 : end), animated: true)
    }
}

struct Bar: View {
    var body: some View {
        Button("NEXT") {}.frame(maxWidth: .infinity, minHeight: 52).background(.indigo, in: .capsule).padding(.horizontal).padding(.bottom, 12)
    }
}

struct Pager: View {
    @Binding var index: Int
    var body: some View {
        switch variant {
        case "A": tabs
        case "B": tabs.ignoresSafeArea(.container, edges: .vertical)
        case "N": tabs.safeAreaBar(edge: .bottom) { Bar() }
        case "H": tabs.ignoresSafeArea(.container, edges: .vertical).safeAreaBar(edge: .bottom) { Bar() }
        case "I": tabs.ignoresSafeArea(.container, edges: .top).safeAreaBar(edge: .bottom) { Bar() }
        case "K": tabs.background(Color.red.opacity(0.001)).ignoresSafeArea(.container, edges: .vertical).safeAreaBar(edge: .bottom) { Bar() }
        case "L": tabs.ignoresSafeArea(.container, edges: .vertical).safeAreaInset(edge: .bottom) { Bar() }
        case "C": lazy
        case "D": lazy.ignoresSafeArea(.container, edges: .vertical)
        case "E":
            GeometryReader { geo in
                TabView(selection: $index) {
                    ForEach(0..<pageCount, id: \.self) { i in
                        Page(i: i, index: $index)
                            .safeAreaPadding(.top, geo.safeAreaInsets.top)
                            .safeAreaPadding(.bottom, geo.safeAreaInsets.bottom)
                            .tag(i)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .ignoresSafeArea(.container, edges: .vertical)
            }
        case "G": lazy.scrollClipDisabled()
        default: Page(i: index, index: $index)
        }
    }
    var tabs: some View {
        TabView(selection: $index) {
            ForEach(0..<pageCount, id: \.self) { i in Page(i: i, index: $index).tag(i) }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
    }
    var lazy: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(0..<pageCount, id: \.self) { i in
                    Page(i: i, index: $index).containerRelativeFrame(.horizontal).id(i)
                }
            }
            .scrollTargetLayout()
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: Binding(get: { index }, set: { if let v = $0 { index = v } }))
    }
}

struct Page: View {
    let i: Int
    @Binding var index: Int
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Text("Header of page \(i)").accessibilityIdentifier("header\(i)").font(.largeTitle).padding(.top, 8)
                HStack {
                    Button("prev") { withAnimation { index = max(0, index - 1) } }
                    Circle().fill(.orange.gradient).frame(height: 220)
                    Button("next") { withAnimation { index = min(pageCount - 1, index + 1) } }
                }.padding(.horizontal)
                NavigationLink("deeper") { Text("DEEP").navigationTitle("DEEP") }
                if i % 2 == 1 {
                    Text("Empty period")
                } else {
                    VStack(spacing: 0) {
                        ForEach(0..<14, id: \.self) { r in
                            HStack {
                                Circle().fill(Color(hue: Double(r) / 14, saturation: 0.8, brightness: 0.9)).frame(width: 44)
                                Text("Row \(r) of page \(i)"); Spacer(); Text("\(r * 12345) T").bold()
                            }.padding(12)
                            Divider()
                        }
                        Text("LAST \(i)").padding()
                    }
                    .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 24))
                    .padding(.horizontal)
                }
            }
        }
        .accessibilityIdentifier("page\(i)")
    }
}

struct EdgeOnly: UIViewControllerRepresentable {
    final class C: UIViewController {
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            navigationController?.interactiveContentPopGestureRecognizer?.isEnabled = false
        }
        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            navigationController?.interactiveContentPopGestureRecognizer?.isEnabled = true
        }
    }
    func makeUIViewController(context: Context) -> C { C() }
    func updateUIViewController(_ c: C, context: Context) {}
}

