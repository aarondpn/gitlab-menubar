import Foundation

/// `PipelineStatusEnum` from GraphQL.
public enum PipelineStatus: TolerantStringEnum {
    case created, waitingForResource, preparing, waitingForCallback, pending, running
    case failed, success, canceling, canceled, skipped, manual, scheduled
    case unknown(String)

    /// All values this app knows about.
    public static let knownCases: [PipelineStatus] = [
        .created, .waitingForResource, .preparing, .waitingForCallback, .pending, .running,
        .failed, .success, .canceling, .canceled, .skipped, .manual, .scheduled,
    ]

    public init(rawValue: String) {
        let upper = rawValue.uppercased()
        self = Self.knownCases.first { $0.rawValue == upper } ?? .unknown(rawValue)
    }

    public var rawValue: String {
        switch self {
        case .created: "CREATED"
        case .waitingForResource: "WAITING_FOR_RESOURCE"
        case .preparing: "PREPARING"
        case .waitingForCallback: "WAITING_FOR_CALLBACK"
        case .pending: "PENDING"
        case .running: "RUNNING"
        case .failed: "FAILED"
        case .success: "SUCCESS"
        case .canceling: "CANCELING"
        case .canceled: "CANCELED"
        case .skipped: "SKIPPED"
        case .manual: "MANUAL"
        case .scheduled: "SCHEDULED"
        case .unknown(let raw): raw
        }
    }

    /// The visual family used for icon and colour.
    public var family: PipelineStatusFamily {
        switch self {
        case .created, .waitingForResource, .preparing, .waitingForCallback, .pending, .scheduled: .pending
        case .running: .running
        case .failed: .failed
        case .success: .success
        case .canceling, .canceled: .canceled
        case .skipped: .skipped
        case .manual: .manual
        case .unknown: .unknown
        }
    }

    /// User-facing label ("Running", "Waiting for resource", ...).
    public var title: String {
        switch self {
        case .created: "Created"
        case .waitingForResource: "Waiting for resource"
        case .preparing: "Preparing"
        case .waitingForCallback: "Waiting for callback"
        case .pending: "Pending"
        case .running: "Running"
        case .failed: "Failed"
        case .success: "Passed"
        case .canceling: "Canceling"
        case .canceled: "Canceled"
        case .skipped: "Skipped"
        case .manual: "Manual action needed"
        case .scheduled: "Scheduled"
        case .unknown(let raw): raw.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }
}

/// Coarse pipeline status family; the UI maps each family to one icon and one semantic colour.
public enum PipelineStatusFamily: String, CaseIterable, Codable, Hashable, Sendable {
    case pending, running, success, failed, canceled, skipped, manual, unknown

    /// Not finished yet (pending or running).
    public var isInProgress: Bool { self == .pending || self == .running }

    /// Suggested SF Symbol.
    public var symbolName: String {
        switch self {
        case .pending: "clock"
        case .running: "circle.dotted.circle"
        case .success: "checkmark.circle.fill"
        case .failed: "xmark.circle.fill"
        case .canceled: "slash.circle"
        case .skipped: "forward.circle"
        case .manual: "gearshape.circle"
        case .unknown: "questionmark.circle"
        }
    }

    /// Generic label for the family ("Pipeline running").
    public var title: String {
        switch self {
        case .pending: "Pipeline pending"
        case .running: "Pipeline running"
        case .success: "Pipeline passed"
        case .failed: "Pipeline failed"
        case .canceled: "Pipeline canceled"
        case .skipped: "Pipeline skipped"
        case .manual: "Pipeline waiting for manual action"
        case .unknown: "Pipeline status unknown"
        }
    }
}

/// The head pipeline of a merge request.
public struct Pipeline: Codable, Hashable, Sendable {
    /// GraphQL global id, if known.
    public var id: String?
    public var status: PipelineStatus
    /// Pipeline page as delivered (`headPipeline.path` is usually RELATIVE). Open it only via
    /// `MergeRequestItem.pipelineURL` (resolved and checked by `LinkPolicy`).
    public var webURL: URL?
    /// Number of failed jobs, nil when the server doesn't report it.
    public var failedJobsCount: Int?
    /// Server-provided label (`detailedStatus.label`, e.g. "passed with warnings").
    public var label: String?

    public init(id: String? = nil, status: PipelineStatus, webURL: URL? = nil, failedJobsCount: Int? = nil, label: String? = nil) {
        self.id = id
        self.status = status
        self.webURL = webURL
        self.failedJobsCount = failedJobsCount
        self.label = label
    }

    /// Best label for a tooltip: the server label when present, else the status title.
    public var displayLabel: String {
        if let label, !label.isEmpty { return label.prefix(1).uppercased() + label.dropFirst() }
        return status.title
    }
}
