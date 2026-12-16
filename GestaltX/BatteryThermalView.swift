// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import Darwin

private enum DynamicIOKit {
    private static let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW)

    typealias IOServiceMatchingFunc = @convention(c) (UnsafePointer<CChar>) -> CFMutableDictionary?
    typealias IOServiceGetMatchingServiceFunc = @convention(c) (mach_port_t, CFDictionary?) -> mach_port_t
    typealias IORegistryEntryCreateCFPropertiesFunc = @convention(c) (mach_port_t, UnsafeMutablePointer<Unmanaged<CFMutableDictionary>?>, CFAllocator?, UInt32) -> kern_return_t
    typealias IOObjectReleaseFunc = @convention(c) (mach_port_t) -> kern_return_t

    static let IOServiceMatching: IOServiceMatchingFunc? = {
        guard let sym = dlsym(handle, "IOServiceMatching") else { return nil }
        return unsafeBitCast(sym, to: IOServiceMatchingFunc.self)
    }()

    static let IOServiceGetMatchingService: IOServiceGetMatchingServiceFunc? = {
        guard let sym = dlsym(handle, "IOServiceGetMatchingService") else { return nil }
        return unsafeBitCast(sym, to: IOServiceGetMatchingServiceFunc.self)
    }()

    static let IORegistryEntryCreateCFProperties: IORegistryEntryCreateCFPropertiesFunc? = {
        guard let sym = dlsym(handle, "IORegistryEntryCreateCFProperties") else { return nil }
        return unsafeBitCast(sym, to: IORegistryEntryCreateCFPropertiesFunc.self)
    }()

    static let IOObjectRelease: IOObjectReleaseFunc? = {
        guard let sym = dlsym(handle, "IOObjectRelease") else { return nil }
        return unsafeBitCast(sym, to: IOObjectReleaseFunc.self)
    }()
}

struct BatteryThermalView: View {
    @State private var cycleCount: Int = 0
    @State private var designCapacity: Int = 0
    @State private var maxCapacity: Int = 0
    @State private var rawMaxCapacity: Int = 0
    @State private var temperature: Double = 0.0
    @State private var voltage: Double = 0.0
    @State private var amperage: Int = 0
    @State private var isCharging: Bool = false
    @State private var statusMessage: String?

    private var healthPercentage: Double {
        guard designCapacity > 0 else { return 0 }
        let effectiveMax = rawMaxCapacity > 0 ? rawMaxCapacity : maxCapacity
        return min(100.0, (Double(effectiveMax) / Double(designCapacity)) * 100.0)
    }

    var body: some View {
        Form {
            Section(L("Battery Health")) {
                LabeledContent(L("Health"), value: designCapacity > 0 ? String(format: "%.1f%%", healthPercentage) : L("Unavailable"))
                LabeledContent(L("Cycle Count"), value: cycleCount > 0 ? "\(cycleCount)" : L("Unavailable"))
                LabeledContent(L("Current Max Capacity"), value: maxCapacity > 0 ? "\(maxCapacity) mAh" : L("Unavailable"))
                LabeledContent(L("Design Capacity"), value: designCapacity > 0 ? "\(designCapacity) mAh" : L("Unavailable"))
            }

            Section(L("Thermal & Power")) {
                LabeledContent(L("Temperature"), value: temperature > 0 ? String(format: "%.1f °C", temperature) : L("Unavailable"))
                LabeledContent(L("Voltage"), value: voltage > 0 ? String(format: "%.2f V", voltage) : L("Unavailable"))
                LabeledContent(L("Amperage"), value: amperage != 0 ? "\(amperage) mA" : L("Unavailable"))
                LabeledContent(L("State"), value: isCharging ? L("Charging") : L("Discharging"))
            }

            Section {
                Button {
                    refreshBatteryStats()
                } label: {
                    Label(L("Refresh Telemetry"), systemImage: "arrow.clockwise")
                }
            } footer: {
                if let statusMessage {
                    Text(statusMessage)
                } else {
                    Text(L("Reads live IOKit AppleSmartBattery telemetry directly from the device hardware."))
                }
            }
        }
        .navigationTitle(L("Battery & Thermal"))
        .onAppear { refreshBatteryStats() }
    }

    private func refreshBatteryStats() {
        guard let matchingFunc = DynamicIOKit.IOServiceMatching,
              let getServiceFunc = DynamicIOKit.IOServiceGetMatchingService,
              let createPropsFunc = DynamicIOKit.IORegistryEntryCreateCFProperties,
              let releaseFunc = DynamicIOKit.IOObjectRelease else {
            statusMessage = L("IOKit framework unavailable.")
            return
        }

        let service = getServiceFunc(0, matchingFunc("AppleSmartBattery"))
        guard service != 0 else {
            statusMessage = L("Unable to access AppleSmartBattery service.")
            return
        }
        defer { _ = releaseFunc(service) }

        var props: Unmanaged<CFMutableDictionary>?
        guard createPropsFunc(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let dict = props?.takeRetainedValue() as? [String: Any] else {
            statusMessage = L("Failed to read battery registry properties.")
            return
        }

        cycleCount = dict["CycleCount"] as? Int ?? 0
        designCapacity = dict["DesignCapacity"] as? Int ?? 0
        maxCapacity = dict["NominalChargeCapacity"] as? Int ?? (dict["MaxCapacity"] as? Int ?? 0)
        rawMaxCapacity = dict["AppleRawMaxCapacity"] as? Int ?? 0
        if let rawTemp = dict["Temperature"] as? Double {
            temperature = rawTemp / 100.0
        }
        if let rawVolt = dict["Voltage"] as? Double {
            voltage = rawVolt / 1000.0
        }
        amperage = dict["Amperage"] as? Int ?? 0
        isCharging = dict["IsCharging"] as? Bool ?? false
        statusMessage = nil
    }
}
