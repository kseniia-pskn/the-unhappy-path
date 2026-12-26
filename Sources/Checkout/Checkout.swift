import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct Order: Codable, Equatable, Sendable {
    public let id: UUID
    public let sku: String
    public init(id: UUID = UUID(), sku: String = "SHOE-39") {
        self.id = id
        self.sku = sku
    }
}

public enum Fault: String, Sendable { case none, before, after, unavailable }
public enum Outcome: String, Equatable, Sendable {
    case unknown, absent, confirmed, conflict
}

public struct Journal: Sendable {
    private let url: URL
    public init(url: URL) { self.url = url }
    public func load() throws -> Order {
        try JSONDecoder().decode(Order.self, from: Data(contentsOf: url))
    }
    // One writer, one logical checkout. Never silently replace a damaged record.
    public func prepare() throws -> Order {
        if FileManager.default.fileExists(atPath: url.path) { return try load() }
        let order = Order()
        try JSONEncoder().encode(order).write(to: url, options: .atomic)
        return order
    }
}

public struct Request: Equatable, Sendable {
    public let order: Order
    public let token: UUID
    public init(order: Order) {
        self.order = order
        token = UUID()
    }
}

public struct Screen: Sendable {
    public private(set) var outcome = Outcome.unknown
    private var active: Request?
    private var confirmed: Order?
    public init() {}
    public mutating func begin(_ order: Order) -> Request {
        let request = Request(order: order)
        active = request
        if confirmed != order { outcome = .unknown }
        return request
    }
    public mutating func receive(_ result: Outcome, for request: Request) {
        guard active == request else { return }
        active = nil
        if result == .confirmed { confirmed = request.order }
        if confirmed != request.order || result == .confirmed { outcome = result }
    }
}

public struct Service: Sendable {
    public let base: URL
    public init(base: URL) { self.base = base }
    public func perform(_ order: Order, checkOnly: Bool, fault: Fault = .none) async -> Outcome {
        let url = base.appendingPathComponent("orders").appendingPathComponent(order.id.uuidString)
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4)
        request.setValue(fault.rawValue, forHTTPHeaderField: "X-Demo-Fault")
        do {
            if !checkOnly {
                request.httpMethod = "POST"
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.httpBody = try JSONEncoder().encode(order)
            }
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { return .unknown }
            switch http.statusCode {
            case 200, 201:
                let receipt = try JSONDecoder().decode(Order.self, from: data)
                return receipt == order ? .confirmed : .conflict
            case 404 where checkOnly: return .absent
            case 409: return .conflict
            default: return .unknown
            }
        } catch {
            // A cancelled URLSession task tells us nothing about the commit.
            return .unknown
        }
    }
}
