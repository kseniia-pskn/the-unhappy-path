// Standalone SwiftUI example. Add this file to a macOS app linked to Checkout.
// Keep the app's generated @main entry point. Use CheckoutDemo() in WindowGroup.
import SwiftUI
import Foundation
import Checkout

@MainActor
struct CheckoutDemo: View {
    @State private var screen = Screen()
    @State private var busy = false
    @State private var log = "Choose a failure. Check the server before you retry."
    @State private var reference = ""
    private let service = Service(base: URL(string: "http://127.0.0.1:8765")!)
    private var file: URL {
        URL.documentsDirectory.appendingPathComponent("checkout-lab-order.json")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Did my order go through?").font(.largeTitle.bold())
            Label("Everyday trainer · Size 39", systemImage: "shippingbox")
            Text(screen.outcome.rawValue.uppercased()).font(.headline.monospaced())
            Text(log).fixedSize(horizontal: false, vertical: true)
            Text(reference).font(.caption.monospaced()).textSelection(.enabled)
            HStack {
                Button("Lose request") { run(.before) }
                Button("Lose response") { run(.after) }
            }
            HStack {
                Button("Check status") { run(.none, check: true) }
                Button("Retry same order") { run(.none, retry: true) }
                Button("New demo") { reset() }
            }
        }
        .disabled(busy)
        .padding(28)
        .frame(minWidth: 540, minHeight: 330)
        .onAppear {
            if FileManager.default.fileExists(atPath: file.path) {
                log = "Order on disk. Check its status after restart."
            }
        }
    }

    private func run(_ fault: Fault, check: Bool = false, retry: Bool = false) {
        guard !busy else { return }
        let journal = Journal(url: file)
        do {
            let order = try ((check || retry) ? journal.load() : journal.prepare())
            let request = screen.begin(order)
            reference = order.id.uuidString
            busy = true
            Task { @MainActor in
                let result = await service.perform(order, checkOnly: check, fault: fault)
                screen.receive(result, for: request)
                switch screen.outcome {
                case .unknown: log = "No conclusive answer. Check this order again."
                case .absent: log = "No order recorded. Retry with the original ID."
                case .confirmed: log = "The server has a matching order."
                case .conflict: log = "The ID and item disagree. Stop and investigate."
                }
                busy = false
            }
        } catch {
            log = "No readable order. Start a demo before checking or retrying."
        }
    }

    private func reset() {
        // Demo reset forgets only this local fixture. It never cancels a server order.
        do {
            if FileManager.default.fileExists(atPath: file.path) {
                try FileManager.default.removeItem(at: file)
            }
            screen = Screen()
            reference = ""
            log = "Ready for a separate demo order."
        } catch {
            log = "Could not reset local state."
        }
    }
}
