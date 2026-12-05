//
//  FlowWidget.swift
//  桌面小组件：只显示「跳点 / 免流」一行
//
import WidgetKit
import SwiftUI

struct FlowEntry: TimelineEntry {
    let date: Date
    let summary: FlowSummary
}

struct FlowProvider: TimelineProvider {
    func placeholder(in context: Context) -> FlowEntry {
        FlowEntry(date: Date(), summary: FlowSummary(jump: "92KB", free: "51KB"))
    }

    func getSnapshot(in context: Context, completion: @escaping (FlowEntry) -> Void) {
        completion(FlowEntry(date: Date(), summary: FlowShared.load()))
    }

    // 跟随主 App 里设置的自动刷新间隔
    func getTimeline(in context: Context, completion: @escaping (Timeline<FlowEntry>) -> Void) {
        let s = FlowShared.load()
        let interval = UserDefaults(suiteName: FlowShared.suite)?.double(forKey: "flow.refresh") ?? 180
        let next = Date().addingTimeInterval(max(60, interval))
        completion(Timeline(entries: [FlowEntry(date: Date(), summary: s)], policy: .after(next)))
    }
}

struct FlowWidgetEntryView: View {
    var entry: FlowEntry

    var body: some View {
        VStack(spacing: 2) {
            Text("跳点:\(entry.summary.jump)  免流:\(entry.summary.free)")
                .font(.system(size: 12, weight: .regular, design: .monospaced))
                .minimumScaleFactor(0.7)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.opacity(0.62))
        .foregroundColor(.white)
        .widgetBackgroundCompat()
    }
}

extension View {
    @ViewBuilder
    func widgetBackgroundCompat() -> some View {
        if #available(iOSApplicationExtension 17.0, *) {
            self.containerBackground(.clear, for: .widget)
        } else {
            self
        }
    }
}

@main
struct FlowWidget: Widget {
    let kind: String = "FlowWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: FlowProvider()) { entry in
            FlowWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("流量监控")
        .description("显示跳点与免流")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryInline, .accessoryCircular])
    }
}
