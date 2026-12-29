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
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("x", systemImage: "face.smiling") {} } }
            .task {
                for i in 0..<200 {
                    try? await Task.sleep(for: .seconds(1.5))
                    dump(i)
                }
            }
    }
}

struct Pager: View {
    @Binding var index: Int
    var body: some View {
        switch variant {
        case "A": tabs
        case "B": tabs.ignoresSafeArea(.container, edges: .vertical)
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
                Text("Header of page \(i)").font(.largeTitle).padding(.top, 8)
                HStack {
                    Button("prev") { withAnimation { index = max(0, index - 1) } }
                    Circle().fill(.orange.gradient).frame(height: 220)
                    Button("next") { withAnimation { index = min(pageCount - 1, index + 1) } }
                }.padding(.horizontal)
                if i == 3 {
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

func dump(_ n: Int) {
    guard let dir = env["OUT"] else { return }
    var s = ""
    func walk(_ v: UIView, _ d: Int) {
        if let sv = v as? UIScrollView {
            let f = sv.convert(sv.bounds, to: nil)
            s += "\(String(repeating: " ", count: d))\(type(of: sv)) frame=\(f.integral) clip=\(sv.clipsToBounds) adj=\(sv.adjustedContentInset) inset=\(sv.contentInset) sa=\(sv.safeAreaInsets) off=\(sv.contentOffset) size=\(sv.contentSize)\n"
        }
        v.subviews.forEach { walk($0, d + 1) }
    }
    for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
        for w in scene.windows { walk(w, 0) }
    }
    try? s.write(toFile: "\(dir)/\(env["TAG"] ?? "")\(variant)-dump-\(n % 8).txt", atomically: true, encoding: .utf8)
}
