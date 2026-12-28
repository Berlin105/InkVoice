/// A single, explicit request, scoped to one process and consumed even on failure.
public struct ReturnRequest<Field: Equatable> {
    private var field: Field?

    public init() {}

    public var target: Field? { field }
    public var pending: Bool { field != nil }

    public mutating func request(_ target: Field) { field = target }
    public mutating func cancel() { field = nil }

    public static func confirms(expected: String, observed: String?) -> Bool {
        guard expected.contains(where: { !$0.isWhitespace }), let observed else { return false }
        return expected == observed
    }
}
