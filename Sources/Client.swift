import Foundation
import SwiftUI

// MARK: - Models

struct SyncVersion: Codable { let version, os, arch: String }
struct SyncStatus: Codable { let myID: String; let uptime: Int }

struct PeerInfo: Codable {
    let connected, paused, isLocal: Bool
    let clientVersion, address, type: String
    let inBytesTotal, outBytesTotal: Int
}

struct ConnectionsResponse: Codable {
    let connections: [String: PeerInfo]
    let total: TrafficTotal
}

struct TrafficTotal: Codable { let inBytesTotal, outBytesTotal: Int }
struct FolderStat: Codable { let lastFile: LastFile; let lastScan: String }
struct LastFile: Codable { let at, filename: String; let deleted: Bool }
struct DeviceConfig: Codable { let deviceID: String; let name: String? }
struct FolderConfig: Codable { let id: String; let label: String?; let path: String? }

struct FolderDBStatus: Codable {
    let globalFiles, globalDirectories, globalBytes: Int
    let localFiles, localDirectories, localBytes: Int
    let needFiles, needBytes, needTotalItems: Int
    let inSyncFiles, inSyncBytes: Int
    let state, stateChanged: String
    let errors: Int
    let error: String

    var syncPct: Double {
        guard globalBytes > 0 else { return 1.0 }
        return 1.0 - Double(needBytes) / Double(globalBytes)
    }
    var isSynced: Bool { needBytes == 0 && needFiles == 0 }
}

struct TrafficSample {
    let rateIn: Double
    let rateOut: Double
}

struct SyncEvent: Identifiable {
    let id: Int
    let time: Date
    let type: String
    let folder: String?
    let message: String
}

// MARK: - Client

@MainActor
class SyncthingClient: ObservableObject {
    @Published var version: SyncVersion?
    @Published var status: SyncStatus?
    @Published var connections: ConnectionsResponse?
    @Published var folderStats: [String: FolderStat] = [:]
    @Published var folderDBStatus: [String: FolderDBStatus] = [:]
    @Published var devices: [DeviceConfig] = []
    @Published var folders: [FolderConfig] = []
    @Published var events: [SyncEvent] = []
    @Published var error: String?

    private(set) var baseURL = "http://127.0.0.1:8384"
    private var apiKey = ""
    private var pollTask: Task<Void, Never>?
    private var lastEventID = 0
    private var consecutiveFailures = 0
    private var lastTrafficIn = 0
    private var lastTrafficOut = 0
    private var lastTrafficTime: Date?
    @Published var rateIn = 0.0   // bytes/sec
    @Published var rateOut = 0.0  // bytes/sec
    @Published var trafficHistory: [TrafficSample] = []
    private let maxSamples = 60  // 5 min at 5s intervals

    enum SyncState: String {
        case ok, syncing, scanning, error, nopeers, offline
    }

    var state: SyncState {
        guard error == nil, connections != nil else { return .offline }
        if folderDBStatus.values.contains(where: { $0.errors > 0 }) { return .error }
        if folderDBStatus.values.contains(where: { $0.state == "syncing" }) { return .syncing }
        if folderDBStatus.values.contains(where: { $0.state == "scanning" }) { return .scanning }
        if connectedCount == 0 { return .nopeers }
        return .ok
    }

    var statusIcon: String {
        switch state {
        case .ok:       return "checkmark.icloud"
        case .syncing:  return "arrow.clockwise.icloud"
        case .scanning: return "ellipsis.icloud"
        case .error:    return "exclamationmark.icloud"
        case .nopeers:  return "bolt.horizontal.icloud"
        case .offline:  return "xmark.icloud"
        }
    }

    var connectedCount: Int { connections?.connections.values.filter(\.connected).count ?? 0 }
    var totalCount: Int { connections?.connections.count ?? 0 }

    func deviceName(for id: String) -> String {
        if let name = devices.first(where: { $0.deviceID == id })?.name, !name.isEmpty { return name }
        return String(id.prefix(7))
    }

    func folderLabel(for id: String) -> String {
        if let label = folders.first(where: { $0.id == id })?.label, !label.isEmpty { return label }
        return id
    }

    func folderPath(for id: String) -> String? {
        folders.first(where: { $0.id == id })?.path
    }

    init() {
        loadConfig()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    deinit { pollTask?.cancel() }

    private func loadConfig() {
        let paths = [
            NSHomeDirectory() + "/Library/Application Support/Syncthing/config.xml",
            NSHomeDirectory() + "/.config/syncthing/config.xml",
        ]
        guard let path = paths.first(where: { FileManager.default.fileExists(atPath: $0) }),
              let xml = try? String(contentsOfFile: path, encoding: .utf8) else {
            error = "Syncthing config not found"
            return
        }
        if let a = xml.range(of: "<apikey>"), let b = xml.range(of: "</apikey>") {
            apiKey = String(xml[a.upperBound..<b.lowerBound])
        }
        if let gs = xml.range(of: "<gui"), let ge = xml.range(of: "</gui>") {
            let gui = String(xml[gs.lowerBound..<ge.upperBound])
            let scheme = gui.contains("tls=\"true\"") ? "https" : "http"
            if let a = gui.range(of: "<address>"), let b = gui.range(of: "</address>") {
                baseURL = "\(scheme)://\(gui[a.upperBound..<b.lowerBound])"
            }
        }
    }

    func refresh() async {
        do {
            async let v: SyncVersion = fetch("/rest/system/version")
            async let s: SyncStatus = fetch("/rest/system/status")
            async let c: ConnectionsResponse = fetch("/rest/system/connections")
            async let fs: [String: FolderStat] = fetch("/rest/stats/folder")
            async let dc: [DeviceConfig] = fetch("/rest/config/devices")
            async let fc: [FolderConfig] = fetch("/rest/config/folders")
            version = try await v
            status = try await s
            connections = try await c
            folderStats = try await fs
            devices = try await dc
            folders = try await fc
            error = nil

            // Compute traffic rates
            if let total = connections?.total, let prev = lastTrafficTime {
                let dt = Date().timeIntervalSince(prev)
                if dt > 0 {
                    rateIn = Double(total.inBytesTotal - lastTrafficIn) / dt
                    rateOut = Double(total.outBytesTotal - lastTrafficOut) / dt
                }
            }
            if let total = connections?.total {
                lastTrafficIn = total.inBytesTotal
                lastTrafficOut = total.outBytesTotal
                lastTrafficTime = Date()
                trafficHistory.append(TrafficSample(rateIn: rateIn, rateOut: rateOut))
                if trafficHistory.count > maxSamples {
                    trafficHistory.removeFirst(trafficHistory.count - maxSamples)
                }
            }
        } catch {
            consecutiveFailures += 1
            // Re-read config after 3 consecutive failures (Syncthing may have restarted)
            if consecutiveFailures == 3 {
                loadConfig()
                lastEventID = 0
            }
            self.error = error.localizedDescription
            return
        }
        consecutiveFailures = 0

        // Per-folder DB status (needs folder IDs from above)
        var dbStatus: [String: FolderDBStatus] = [:]
        for folder in folders {
            if let st: FolderDBStatus = try? await fetch("/rest/db/status?folder=\(folder.id)") {
                dbStatus[folder.id] = st
            }
        }
        folderDBStatus = dbStatus

        await pollEvents()
    }

    // MARK: - Events

    private static let trackedEvents = [
        "StateChanged", "LocalIndexUpdated", "RemoteIndexUpdated",
        "DeviceConnected", "DeviceDisconnected", "ItemFinished", "FolderErrors",
    ].joined(separator: ",")

    private func pollEvents() async {
        let timeout = lastEventID == 0 ? "" : "&timeout=1"
        let urlStr = "\(baseURL)/rest/events?since=\(lastEventID)&limit=50&events=\(Self.trackedEvents)\(timeout)"
        guard let url = URL(string: urlStr) else { return }

        var req = URLRequest(url: url)
        req.addValue(apiKey, forHTTPHeaderField: "X-API-Key")
        req.timeoutInterval = 3

        guard let (data, _) = try? await URLSession.shared.data(for: req) else { return }
        let newEvents = parseEvents(from: data)

        if let maxID = newEvents.map(\.id).max() {
            lastEventID = maxID
        }
        if !newEvents.isEmpty {
            events = Array((newEvents.reversed() + events).prefix(50))
        }
    }

    private func parseEvents(from data: Data) -> [SyncEvent] {
        guard let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        let fmtFrac = ISO8601DateFormatter()
        fmtFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let fmtPlain = ISO8601DateFormatter()
        fmtPlain.formatOptions = [.withInternetDateTime]

        return arr.compactMap { dict -> SyncEvent? in
            guard let id = dict["id"] as? Int,
                  let timeStr = dict["time"] as? String,
                  let type = dict["type"] as? String,
                  let d = dict["data"] as? [String: Any] else { return nil }

            let time = fmtFrac.date(from: timeStr) ?? fmtPlain.date(from: timeStr) ?? Date()
            let folderID = d["folder"] as? String
            let folder = folderID.map { folderLabel(for: $0) }

            let message: String
            switch type {
            case "StateChanged":
                let from = d["from"] as? String ?? "?"
                let to = d["to"] as? String ?? "?"
                // Only show meaningful transitions
                guard to == "syncing" || from == "syncing" || to == "error" || from == "error" else { return nil }
                message = "\(from) -> \(to)"

            case "LocalIndexUpdated":
                let files = d["filenames"] as? [String] ?? []
                let count = d["items"] as? Int ?? files.count
                if count == 1, let name = files.first {
                    message = shortName(name) + " changed locally"
                } else {
                    message = "\(count) files changed locally"
                }

            case "RemoteIndexUpdated":
                let devID = d["device"] as? String ?? "?"
                let count = d["items"] as? Int ?? 0
                message = "\(count) file(s) from \(deviceName(for: devID))"

            case "DeviceConnected":
                let devID = d["id"] as? String ?? "?"
                message = "\(deviceName(for: devID)) connected"

            case "DeviceDisconnected":
                let devID = d["id"] as? String ?? "?"
                message = "\(deviceName(for: devID)) disconnected"

            case "ItemFinished":
                let file = d["item"] as? String ?? "?"
                let action = d["action"] as? String ?? "synced"
                message = "\(shortName(file)) \(action)"

            case "FolderErrors":
                let errs = d["errors"] as? [[String: Any]] ?? []
                message = "\(errs.count) error(s)"

            default:
                message = type
            }

            return SyncEvent(id: id, time: time, type: type, folder: folder, message: message)
        }
    }

    private func shortName(_ path: String) -> String {
        path.split(separator: "/").last.map(String.init) ?? path
    }

    // MARK: - Networking

    private func fetch<T: Decodable>(_ path: String) async throws -> T {
        guard let url = URL(string: baseURL + path) else { throw URLError(.badURL) }
        var req = URLRequest(url: url)
        req.addValue(apiKey, forHTTPHeaderField: "X-API-Key")
        let (data, _) = try await URLSession.shared.data(for: req)
        return try JSONDecoder().decode(T.self, from: data)
    }
}
