import Foundation
import Checkout

@main struct Client {
    static func main() async throws {
        let args = CommandLine.arguments
        guard args.count == 5, let port = UInt16(args[1]), ["send", "check", "retry"].contains(args[3]),
              let fault = Fault(rawValue: args[4]) else {
            print("order-client PORT JOURNAL send|check|retry none|before|after|unavailable")
            return
        }
        let journal = Journal(url: URL(fileURLWithPath: args[2]))
        let order = try args[3] == "send" ? journal.prepare() : journal.load()
        let service = Service(base: URL(string: "http://127.0.0.1:\(port)")!)
        let state = await service.perform(order, checkOnly: args[3] == "check", fault: fault)
        print("\(order.id.uuidString) \(state.rawValue)")
    }
}
