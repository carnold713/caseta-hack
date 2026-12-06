import SwiftUI
import WidgetKit
import ActivityKit
import AppIntents

/// A running sleep timer on the Lock Screen and in the Dynamic Island: what fades out, when, a countdown, and
/// Off now / Add 15 min (Android: TimerNotifications.java).
struct TimerLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TimerAttributes.self) { ctx in
            TimerLockView(ctx: ctx)
                .padding(16)
                .activityBackgroundTint(Look.background)
                .activitySystemActionForegroundColor(.white)
                .widgetURL(openURL(ctx.attributes.route))
        } dynamicIsland: { ctx in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(ctx.attributes.name, systemImage: "moon.zzz.fill")
                        .font(.subheadline.weight(.medium)).lineLimit(1).foregroundStyle(Look.amber)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Countdown(ctx: ctx).font(.title3.weight(.semibold))
                }
                DynamicIslandExpandedRegion(.bottom) {
                    TimerButtons(ctx: ctx)
                }
            } compactLeading: {
                Image(systemName: "moon.zzz.fill").foregroundStyle(Look.amber)
            } compactTrailing: {
                Countdown(ctx: ctx).frame(maxWidth: 48)
            } minimal: {
                Image(systemName: "moon.zzz.fill").foregroundStyle(Look.amber)
            }
            .widgetURL(openURL(ctx.attributes.route))
            .keylineTint(Look.amber)
        }
    }
}

private func finished(_ ctx: ActivityViewContext<TimerAttributes>) -> Bool { ctx.isStale || ctx.state.endsAt <= Date() }

struct Countdown: View {
    let ctx: ActivityViewContext<TimerAttributes>
    var body: some View {
        if finished(ctx) {
            Text("Off")
        } else {
            Text(timerInterval: Date()...max(Date(), ctx.state.endsAt), countsDown: true)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
        }
    }
}

struct TimerButtons: View {
    let ctx: ActivityViewContext<TimerAttributes>
    var body: some View {
        if !finished(ctx) {
            HStack(spacing: 8) {
                Button(intent: TimerOffNowIntent(key: ctx.attributes.key)) {
                    Label("Off now", systemImage: "power").frame(maxWidth: .infinity)
                }
                .tint(Look.amber)
                Button(intent: TimerAddIntent(key: ctx.attributes.key)) {
                    Label("Add 15 min", systemImage: "plus").frame(maxWidth: .infinity)
                }
                .tint(.white.opacity(0.25))
            }
            .font(.footnote.weight(.semibold))
            .buttonStyle(.borderedProminent)
        }
    }
}

struct TimerLockView: View {
    let ctx: ActivityViewContext<TimerAttributes>
    var body: some View {
        VStack(spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "moon.zzz.fill")
                    .font(.title3)
                    .foregroundStyle(Look.amber)
                    .frame(width: 40, height: 40)
                    .background(Look.tile, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(ctx.attributes.name).font(.headline).foregroundStyle(.white).lineLimit(1)
                    if finished(ctx) {
                        Text("Faded out").font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        Text("Fades out at \(ctx.state.endsAt, style: .time)").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                Countdown(ctx: ctx).font(.title2.weight(.semibold)).foregroundStyle(.white).frame(maxWidth: 90, alignment: .trailing)
            }
            TimerButtons(ctx: ctx)
        }
    }
}
