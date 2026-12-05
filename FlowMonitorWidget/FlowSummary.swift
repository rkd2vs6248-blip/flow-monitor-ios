//
//  FlowSummary.swift
//  主屏小组件与主 App 共享的数据结构（App Group）
//
import Foundation
import WidgetKit

struct FlowSummary: Codable {
    var jump: String = "0KB"
    var free: String = "0KB"
    var updated: Date = Date()
    var account: String = ""
}

enum FlowShared {
    static let suite = "group.com.yg.flowmonitor"
    static let key = "flow.summary"

    static func save(_ s: FlowSummary) {
        guard let d = try? JSONEncoder().encode(s) else { return }
        UserDefaults(suiteName: suite)?.set(d, forKey: key)
    }

    static func load() -> FlowSummary {
        guard let d = UserDefaults(suiteName: suite)?.data(forKey: key),
              let s = try? JSONDecoder().decode(FlowSummary.self, from: d) else {
            return FlowSummary()
        }
        return s
    }
}
