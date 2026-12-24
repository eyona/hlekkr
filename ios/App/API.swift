import Foundation

// The answers of the local API (docs/API.md) this app reads. A list the core
// leaves empty can be null.

struct Status: Decodable, Equatable {
    var state: String
    var deviceId: String
    var name: String
    var version: String
    var devices: Int
    var connected: Int
    var problems: [Problem]?
    var offered: [Offer]?
    var ignored: [Offer]?
    var listen: [String]?
    var network: String?
    var mobileData: MobileData?
}

struct MobileData: Decodable, Equatable {
    var month: String
    var used: Int64
    var cap: Int64?
    var capReached: Bool?
}

struct Problem: Decodable, Equatable {
    var level: String
    var kind: String
    var folder: String?
    var device: String?
    var name: String?
    var message: String?
    var action: String?
    var source: String?
    var sourceName: String?
    var reported: String?
}

struct Offer: Decodable, Equatable, Identifiable {
    var id: String
    var label: String?
    var device: String

    var title: String { label.nonEmpty ?? id }
}

struct Folder: Decodable, Equatable, Identifiable {
    struct FileError: Decodable, Equatable {
        var name: String
        var message: String
        var time: String?
    }

    var id: String
    var label: String?
    var type: String
    var path: String
    var state: String
    var error: String?
    var localFiles: Int
    var localBytes: Int64
    var needFiles: Int
    var needDeletions: Int
    var pendingDeletions: Int
    var receiveOnlyChanges: Int
    var errors: [FileError]?
    var conflicts: [String]?
    var devices: [String]?
    var paused: Bool
    var network: String?
    var waitingNetwork: Bool?
    var mobileMaxFileSize: Int64?
    var sizeLimit: Int64?
    var heldFiles: Int?

    var title: String { label.nonEmpty ?? id }
    var wifiOnly: Bool { network == "wifi-only" }
}

struct Peer: Decodable, Equatable, Identifiable {
    struct Sighting: Decodable, Equatable {
        var at: String?
        var name: String?
    }

    var id: String
    var name: String?
    var trust: String
    var hub: Bool
    var addresses: [String]?
    var connected: Bool
    var lastSeen: String?
    var seenVia: Sighting?
    var problem: String?

    var title: String { name.nonEmpty ?? String(id.prefix(7)) }
    var untrusted: Bool { trust == "untrusted" }
}

struct Backup: Decodable, Equatable {
    var files: Int
    var bytes: Int64
    var onTrusted: Int
    var onNodesOnly: Int
    var nowhere: Int
    var nowhereBytes: Int64
}

struct FilePage: Decodable, Equatable {
    struct File: Decodable, Equatable {
        var name: String
        var trusted: [String]?
        var untrusted: [String]?
    }

    var files: [File]?
    var next: String?
}

struct Conflict: Decodable, Equatable {
    var name: String
    var original: String
    var size: Int64
    var modified: String
    var by: String?
    var originalExists: Bool
    var originalSize: Int64?
    var originalModified: String?
    var originalBy: String?
}

struct PairingCode: Decodable, Equatable {
    struct Matrix: Decodable, Equatable {
        var rows: [String]
    }

    var payload: String
    var expires: String
    var qr: Matrix?
}

struct PairResult: Decodable, Equatable {
    var device: String
    var name: String?
    var trust: String?
    var selfTrust: String?
    var already: Bool?
}

struct Event: Decodable, Equatable {
    var type: String
    var device: String?
    var name: String?
}

extension Optional where Wrapped == String {
    /// The text, nil when there is nothing in it.
    var nonEmpty: String? { self?.isEmpty == false ? self : nil }
}
