import Foundation

/// 闹钟音色：必须是打包进 App 的 .caf（AlarmKit 只能读包内文件）
struct AlarmSoundOption: Identifiable, Hashable {
    let id: String
    let name: String
}

enum SoundConfig {
    private static let key = "shiftAlarm.alarmSound"

    static let options: [AlarmSoundOption] = [
        AlarmSoundOption(id: "default", name: "系统默认")
    ]

    static var currentID: String {
        get { UserDefaults.standard.string(forKey: key) ?? "default" }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    static var currentName: String {
        options.first { $0.id == currentID }?.name ?? "系统默认"
    }

    /// 只有包内真的存在这个 caf 才返回文件名，否则退回系统默认，避免闹钟排不上
    static func bundledFileName() -> String? {
        let id = currentID
        guard id != "default" else { return nil }
        guard Bundle.main.url(forResource: id, withExtension: "caf") != nil else { return nil }
        return id + ".caf"
    }
}
