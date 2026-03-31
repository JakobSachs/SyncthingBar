import SwiftUI
import ServiceManagement

// MARK: - Helpers

func formatBytes(_ n: Int) -> String {
    let units = ["B", "KB", "MB", "GB", "TB"]
    var val = Double(n), i = 0
    while val >= 1024, i < units.count - 1 { val /= 1024; i += 1 }
    return i == 0 ? "\(n) B" : String(format: "%.1f %@", val, units[i])
}

func formatUptime(_ sec: Int) -> String {
    let d = sec / 86400, h = (sec % 86400) / 3600, m = (sec % 3600) / 60
    return d > 0 ? "\(d)d \(h)h" : h > 0 ? "\(h)h \(m)m" : "\(m)m"
}

private let isoFmt: ISO8601DateFormatter = {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime]
    return f
}()

private let relFmt: RelativeDateTimeFormatter = {
    let f = RelativeDateTimeFormatter()
    f.unitsStyle = .abbreviated
    return f
}()

private let timeFmt: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "HH:mm"
    return f
}()

private let dateTimeFmt: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "MMM d HH:mm"
    return f
}()

func relativeDate(_ iso: String) -> String {
    guard let date = isoFmt.date(from: iso) else { return iso }
    return relFmt.localizedString(for: date, relativeTo: Date())
}

func formatEventTime(_ date: Date) -> String {
    (Calendar.current.isDateInToday(date) ? timeFmt : dateTimeFmt).string(from: date)
}

func stateColor(_ state: String) -> Color {
    switch state {
    case "idle": return .green
    case "syncing": return .blue
    case "scanning", "scan-waiting": return .orange
    case "error": return .red
    default: return .gray
    }
}

// MARK: - Status View

struct StatusView: View {
    @ObservedObject var client: SyncthingClient

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            headerSection
            Divider()
            connectionsSection
            Divider()
            foldersSection
            Divider()
            eventsSection
            Divider()
            trafficSection
            Divider()
            actionsSection
        }
        .padding(10)
        .frame(width: 330)
    }

    // MARK: Header

    @ViewBuilder
    private var headerSection: some View {
        if let v = client.version, let s = client.status {
            HStack {
                Text("Syncthing \(v.version)")
                    .font(.headline)
                Spacer()
                Text(formatUptime(s.uptime))
                    .foregroundStyle(.secondary)
            }
        } else if let err = client.error {
            Label(err, systemImage: "xmark.circle")
                .foregroundStyle(.red)
        } else {
            HStack {
                ProgressView().controlSize(.small)
                Text("Connecting...").foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Connections

    @ViewBuilder
    private var connectionsSection: some View {
        HStack {
            Text("Devices").font(.subheadline.weight(.medium))
            Spacer()
            Text("\(client.connectedCount)/\(client.totalCount)")
                .foregroundStyle(.secondary)
                .font(.subheadline)
        }

        if let conns = client.connections {
            let ids = conns.connections.keys.sorted { id1, id2 in
                let c1 = conns.connections[id1]?.connected ?? false
                let c2 = conns.connections[id2]?.connected ?? false
                if c1 != c2 { return c1 }
                return id1 < id2
            }
            ForEach(ids, id: \.self) { id in
                if let peer = conns.connections[id] {
                    peerRow(id: id, peer: peer)
                }
            }
        }
    }

    @ViewBuilder
    private func peerRow(id: String, peer: PeerInfo) -> some View {
        if peer.connected {
            HStack(spacing: 6) {
                Circle().fill(.green).frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 1) {
                    HStack {
                        Text(client.deviceName(for: id))
                            .font(.system(.callout, design: .monospaced))
                        if peer.isLocal {
                            Text("LAN")
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(.blue.opacity(0.15))
                                .cornerRadius(3)
                        }
                        Spacer()
                        Text("up \(formatBytes(peer.outBytesTotal))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 4) {
                        Text(peer.address)
                        Text(peer.clientVersion)
                    }
                    .font(.caption2)
                    .foregroundStyle(.quaternary)
                }
            }
        } else {
            HStack(spacing: 6) {
                Circle()
                    .fill(peer.paused ? .orange.opacity(0.5) : .gray.opacity(0.35))
                    .frame(width: 8, height: 8)
                Text(client.deviceName(for: id))
                    .font(.system(.callout, design: .monospaced))
                    .foregroundStyle(.secondary)
                Text(peer.paused ? "paused" : "offline")
                    .font(.caption)
                    .foregroundStyle(peer.paused ? Color.orange : Color.gray)
            }
        }
    }

    // MARK: Folders

    @ViewBuilder
    private var foldersSection: some View {
        Text("Folders").font(.subheadline.weight(.medium))

        ForEach(client.folders.sorted(by: { client.folderLabel(for: $0.id) < client.folderLabel(for: $1.id) }), id: \.id) { folder in
            folderRow(id: folder.id)
        }
    }

    private func folderRow(id: String) -> some View {
        let db = client.folderDBStatus[id]
        let stat = client.folderStats[id]
        return VStack(alignment: .leading, spacing: 2) {
            // Row 1: name + state
            HStack {
                Text(client.folderLabel(for: id))
                    .font(.system(.callout, design: .monospaced))
                    .help(client.folderPath(for: id) ?? id)
                Spacer()
                if let db {
                    if db.isSynced && db.state == "idle" {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.green)
                    } else {
                        Text(db.state)
                            .font(.caption2.weight(.medium))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(stateColor(db.state).opacity(0.15))
                            .foregroundStyle(stateColor(db.state))
                            .cornerRadius(3)
                    }
                }
            }

            // Row 2: stats
            if let db {
                HStack(spacing: 0) {
                    Text("\(db.localFiles) files")
                    Text(" \u{00b7} ").foregroundStyle(.quaternary)
                    Text(formatBytes(db.localBytes))
                    if let stat {
                        Text(" \u{00b7} ").foregroundStyle(.quaternary)
                        Text(relativeDate(stat.lastScan))
                    }
                    Spacer()
                    if !db.isSynced {
                        Text("\(Int(db.syncPct * 100))%")
                            .foregroundStyle(.blue)
                    }
                }
                .font(.caption)
                .foregroundStyle(.tertiary)

                // Progress + need (only when syncing)
                if !db.isSynced {
                    ProgressView(value: db.syncPct).tint(.blue)
                    Text("need \(formatBytes(db.needBytes)) (\(db.needFiles) files)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                // Errors
                if db.errors > 0 {
                    HStack(spacing: 3) {
                        Image(systemName: "exclamationmark.triangle.fill")
                        Text(db.error.isEmpty ? "\(db.errors) error(s)" : db.error)
                            .lineLimit(1)
                    }
                    .font(.caption)
                    .foregroundStyle(.red)
                }
            }
        }
        .padding(.vertical, 2)
    }

    // MARK: Events

    @ViewBuilder
    private var eventsSection: some View {
        Text("Recent Activity").font(.subheadline.weight(.medium))

        if client.events.isEmpty {
            Text("no recent activity")
                .font(.caption)
                .foregroundStyle(.tertiary)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(client.events) { event in
                        eventRow(event)
                    }
                }
            }
            .frame(maxHeight: 110)
        }
    }

    private func eventRow(_ event: SyncEvent) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(formatEventTime(event.time))
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(.quaternary)
                .frame(width: 38, alignment: .trailing)

            if let folder = event.folder {
                Text(folder)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.tertiary)
            }

            Text(event.message)
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .lineLimit(1)

            Spacer(minLength: 0)
        }
    }

    // MARK: Traffic

    @ViewBuilder
    private var trafficSection: some View {
        if let total = client.connections?.total {
            TrafficGraph(samples: client.trafficHistory)

            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("down \(formatBytes(total.inBytesTotal))")
                    Text("\(formatBytes(Int(client.rateIn)))/s")
                        .font(.caption2)
                        .foregroundStyle(.quaternary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Text("up \(formatBytes(total.outBytesTotal))")
                    Text("\(formatBytes(Int(client.rateOut)))/s")
                        .font(.caption2)
                        .foregroundStyle(.quaternary)
                }
            }
            .font(.callout)
            .foregroundStyle(.tertiary)
        }
    }

    // MARK: Actions

    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    private var actionsSection: some View {
        VStack(spacing: 6) {
            Toggle(isOn: $launchAtLogin) {
                Text("Launch at login").font(.callout)
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .onChange(of: launchAtLogin) { enabled in
                try? enabled ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
            }

            HStack {
                Button {
                    if let url = URL(string: client.baseURL) { NSWorkspace.shared.open(url) }
                } label: {
                    Label("Web UI", systemImage: "globe")
                }
                Spacer()
                Button {
                    Task { await client.refresh() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                Spacer()
                Button {
                    NSApplication.shared.terminate(nil)
                } label: {
                    Label("Quit", systemImage: "xmark.circle")
                }
            }
            .font(.callout)
            .buttonStyle(.borderless)
        }
    }
}

// MARK: - Traffic Graph

struct TrafficGraph: View {
    let samples: [TrafficSample]

    var body: some View {
        let peak = max(
            samples.map(\.rateOut).max() ?? 0,
            samples.map(\.rateIn).max() ?? 0,
            1 // avoid div-by-zero
        )

        ZStack(alignment: .topLeading) {
            Canvas { ctx, size in
                guard samples.count > 1 else { return }
                let midY = size.height / 2
                let step = size.width / CGFloat(Self.totalSlots - 1)

                // Center line
                let center = Path { p in
                    p.move(to: CGPoint(x: 0, y: midY))
                    p.addLine(to: CGPoint(x: size.width, y: midY))
                }
                ctx.stroke(center, with: .color(.gray.opacity(0.2)), lineWidth: 0.5)

                // Upload: above center (red)
                let upFill = areaPath(samples: samples, step: step, midY: midY, peak: peak,
                                      keyPath: \.rateOut, direction: -1)
                ctx.fill(upFill, with: .color(.red.opacity(0.2)))
                ctx.stroke(linePath(samples: samples, step: step, midY: midY, peak: peak,
                                    keyPath: \.rateOut, direction: -1),
                           with: .color(.red.opacity(0.5)), lineWidth: 1)

                // Download: below center (blue)
                let downFill = areaPath(samples: samples, step: step, midY: midY, peak: peak,
                                        keyPath: \.rateIn, direction: 1)
                ctx.fill(downFill, with: .color(.blue.opacity(0.2)))
                ctx.stroke(linePath(samples: samples, step: step, midY: midY, peak: peak,
                                    keyPath: \.rateIn, direction: 1),
                           with: .color(.blue.opacity(0.5)), lineWidth: 1)
            }
            .frame(height: 48)

            // Labels overlay
            VStack {
                HStack {
                    Text("\(formatBytes(Int(peak)))/s")
                        .foregroundStyle(.red.opacity(0.5))
                    Spacer()
                }
                Spacer()
                HStack {
                    Text("\(formatBytes(Int(peak)))/s")
                        .foregroundStyle(.blue.opacity(0.5))
                    Spacer()
                    Text("last 5m")
                        .foregroundStyle(.quaternary)
                }
            }
            .font(.system(size: 8, design: .monospaced))
            .frame(height: 48)
        }
    }

    private static let totalSlots = 60

    private func areaPath(samples: [TrafficSample], step: CGFloat, midY: CGFloat,
                          peak: Double, keyPath: KeyPath<TrafficSample, Double>,
                          direction: CGFloat) -> Path {
        let offset = CGFloat(Self.totalSlots - samples.count) * step
        return Path { p in
            p.move(to: CGPoint(x: offset, y: midY))
            for (i, s) in samples.enumerated() {
                let x = offset + CGFloat(i) * step
                let y = midY + direction * CGFloat(s[keyPath: keyPath] / peak) * midY
                p.addLine(to: CGPoint(x: x, y: y))
            }
            p.addLine(to: CGPoint(x: offset + CGFloat(samples.count - 1) * step, y: midY))
            p.closeSubpath()
        }
    }

    private func linePath(samples: [TrafficSample], step: CGFloat, midY: CGFloat,
                          peak: Double, keyPath: KeyPath<TrafficSample, Double>,
                          direction: CGFloat) -> Path {
        let offset = CGFloat(Self.totalSlots - samples.count) * step
        return Path { p in
            for (i, s) in samples.enumerated() {
                let x = offset + CGFloat(i) * step
                let y = midY + direction * CGFloat(s[keyPath: keyPath] / peak) * midY
                if i == 0 { p.move(to: CGPoint(x: x, y: y)) }
                else { p.addLine(to: CGPoint(x: x, y: y)) }
            }
        }
    }
}
