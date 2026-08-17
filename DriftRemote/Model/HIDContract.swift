import Foundation

enum HIDContract {
    static let advertisedName = "Drift Remote"

    static let hidServiceUUID = "00001812-0000-1000-8000-00805F9B34FB"
    static let batteryServiceUUID = "0000180F-0000-1000-8000-00805F9B34FB"
    static let batteryLevelUUID = "00002A19-0000-1000-8000-00805F9B34FB"
    static let bootKeyboardInputUUID = "00002A22-0000-1000-8000-00805F9B34FB"
    static let bootKeyboardOutputUUID = "00002A32-0000-1000-8000-00805F9B34FB"
    static let bootMouseInputUUID = "00002A33-0000-1000-8000-00805F9B34FB"
    static let hidInformationUUID = "00002A4A-0000-1000-8000-00805F9B34FB"
    static let reportMapUUID = "00002A4B-0000-1000-8000-00805F9B34FB"
    static let hidControlPointUUID = "00002A4C-0000-1000-8000-00805F9B34FB"
    static let reportUUID = "00002A4D-0000-1000-8000-00805F9B34FB"
    static let protocolModeUUID = "00002A4E-0000-1000-8000-00805F9B34FB"
    static let externalReportReferenceUUID = "00002907-0000-1000-8000-00805F9B34FB"
    static let reportReferenceUUID = "00002908-0000-1000-8000-00805F9B34FB"

    static let allUUIDStrings = [
        hidServiceUUID, batteryServiceUUID, batteryLevelUUID, bootKeyboardInputUUID,
        bootKeyboardOutputUUID, bootMouseInputUUID, hidInformationUUID, reportMapUUID,
        hidControlPointUUID, reportUUID, protocolModeUUID, externalReportReferenceUUID,
        reportReferenceUUID
    ]

    static let hidInformation = Data([0x11, 0x01, 0x00, 0x02])

    static let reportMap: Data = {
        let hex = """
        05 01 09 02 A1 01 85 01 09 01 A1 00 05 09 19 01
        29 03 15 00 25 01 75 01 95 03 81 02 75 05 95 01
        81 03 05 01 09 30 09 31 09 38 15 81 25 7F 75 08
        95 03 81 06 C0 C0
        05 01 09 06 A1 01 85 02 05 07 19 E0 29 E7 15 00
        25 01 75 01 95 08 81 02 95 01 75 08 81 01 19 00
        29 65 15 00 25 65 75 08 95 06 81 00 85 03 05 08
        19 01 29 05 15 00 25 01 75 01 95 05 91 02 75 03
        95 01 91 01 C0
        05 0C 09 01 A1 01 85 04 15 00 26 FF 03 19 00 2A
        FF 03 75 10 95 01 81 00 C0
        05 0C 09 01 A1 01 85 05 05 06 09 20 15 00 25 64
        75 08 95 01 81 02 C0
        """
        return Data(hex.split(whereSeparator: { $0.isWhitespace }).compactMap { UInt8($0, radix: 16) })
    }()
}

enum HIDReport: Equatable {
    case mouseNeutral
    case primaryClick
    case mouseReport(buttons: UInt8, x: Int8, y: Int8, wheel: Int8 = 0)
    case mouse(x: Int8, y: Int8)
    case keyboardNeutral
    case escape
    case home
    case consumerNeutral
    case playPause
    case bootMouseNeutral
    case bootPrimaryClick
    case bootMouseReport(buttons: UInt8, x: Int8, y: Int8)

    var data: Data {
        switch self {
        case .mouseNeutral: Data([0, 0, 0, 0])
        case .primaryClick: Data([1, 0, 0, 0])
        case let .mouseReport(buttons, x, y, wheel):
            Data([buttons & 0x07, UInt8(bitPattern: x), UInt8(bitPattern: y), UInt8(bitPattern: wheel)])
        case let .mouse(x, y): HIDReport.mouseReport(buttons: 0, x: x, y: y).data
        case .keyboardNeutral: Data(repeating: 0, count: 8)
        case .escape: Data([0, 0, 0x29, 0, 0, 0, 0, 0])
        case .home: Data([0x23, 0x02])
        case .consumerNeutral: Data([0, 0])
        case .playPause: Data([0xCD, 0])
        case .bootMouseNeutral: Data([0, 0, 0])
        case .bootPrimaryClick: Data([1, 0, 0])
        case let .bootMouseReport(buttons, x, y): Data([buttons & 0x07, UInt8(bitPattern: x), UInt8(bitPattern: y)])
        }
    }
}

enum BatteryLevel {
    static func byte(from raw: Float) -> UInt8 {
        guard raw.isFinite, raw >= 0 else { return 100 }
        return UInt8(min(100, max(0, Int((raw * 100).rounded()))))
    }
}
