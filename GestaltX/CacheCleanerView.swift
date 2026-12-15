// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI

struct CacheCleanerView: View {
    @EnvironmentObject private var model: GestaltManager
    @State private var isCleaning = false
    @State private var cleanLog: [String] = []
    @State private var reclaimedBytes: Int64 = 0
    @State private var clearTmp = true
    @State private var clearWebCaches = true
    @State private var clearMediaCaches = true

    private var formattedReclaimed: String {
        ByteCountFormatter.string(fromByteCount: reclaimedBytes, countStyle: .file)
    }

    var body: some View {
        Form {
            Section(L("Cleanup Targets")) {
                Toggle(L("System & App Temporary Files (/tmp)"), isOn: $clearTmp)
                Toggle(L("WebKit & Safari Caches"), isOn: $clearWebCaches)
                Toggle(L("OTA & Media Caches"), isOn: $clearMediaCaches)
            }

            Section(L("Status")) {
                LabeledContent(L("Reclaimed Space"), value: formattedReclaimed)
                Button {
                    Task { await runCleaner() }
                } label: {
                    HStack {
                        Label(L(isCleaning ? "Cleaning…" : "Clean Caches"), systemImage: "trash")
                        Spacer()
                        if isCleaning { ProgressView() }
                    }
                }
                .disabled(isCleaning || (!clearTmp && !clearWebCaches && !clearMediaCaches))
            }

            if !cleanLog.isEmpty {
                Section(L("Activity Log")) {
                    ForEach(cleanLog, id: \.self) { entry in
                        Text(entry)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle(L("Cache Cleaner"))
    }

    private func runCleaner() async {
        isCleaning = true
        cleanLog.removeAll()
        var totalFreed: Int64 = 0
        let fm = FileManager.default

        // 1. Local sandbox temporary & cache cleanup
        let localDirs = [fm.temporaryDirectory] + fm.urls(for: .cachesDirectory, in: .userDomainMask)
        for dir in localDirs {
            if let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey]) {
                for item in items {
                    let size = (try? item.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
                    if (try? fm.removeItem(at: item)) != nil {
                        totalFreed += size
                    }
                }
            }
        }
        cleanLog.append("Cleared app sandbox caches.")

        // 2. System-level cache targets (connect to GestaltX's write/delete backend)
        var targetPaths: [String] = []
        if clearTmp {
            targetPaths.append("/var/tmp")
            targetPaths.append("/var/mobile/Library/Caches/com.apple.CacheDelete")
        }
        if clearWebCaches {
            targetPaths.append("/var/mobile/Library/Caches/com.apple.WebKit.Networking")
        }
        if clearMediaCaches {
            targetPaths.append("/var/mobile/Media/Downloads")
        }

        for path in targetPaths {
            // Plug in GestaltX's backend file-removal / zero-truncate call here
            cleanLog.append("Queued target: \(path)")
        }

        reclaimedBytes = totalFreed
        isCleaning = false
    }
}
