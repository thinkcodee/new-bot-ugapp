import ActivityKit
import SwiftUI
import WidgetKit

@main
struct DecisionActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: DecisionAttributes.self) { context in
      HStack(spacing: 12) {
        avatar
        summary(context).font(.headline)
        Spacer()
        Image(systemName: "chevron.right").foregroundStyle(.secondary)
      }
      .padding(18)
      .widgetURL(context.attributes.destination)
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          HStack(spacing: 5) {
            avatar
            Text("NewBot").font(.subheadline.weight(.semibold))
          }
          .padding(.leading, 3)
        }
        DynamicIslandExpandedRegion(.bottom) {
          HStack {
            summary(context).font(.title3.weight(.semibold))
            Spacer()
            Text(context.state.view).font(.subheadline.bold()).foregroundStyle(.black)
              .padding(.horizontal, 22).padding(.vertical, 10)
              .background(.white, in: .capsule)
          }
          .padding(.horizontal, 10).padding(.bottom, 7)
        }
      } compactLeading: {
        avatar
      } compactTrailing: {
        Text(context.isStale ? "•" : "\(context.state.count)")
          .font(.body.bold()).monospacedDigit().foregroundStyle(.white)
          .accessibilityLabel(summary(context))
      } minimal: {
        avatar.accessibilityLabel(summary(context))
      }
      .widgetURL(context.attributes.destination)
    }
  }

  private var avatar: some View {
    Image("Bot").resizable().scaledToFit().frame(width: 24, height: 24)
  }

  private func summary(_ context: ActivityViewContext<DecisionAttributes>) -> Text {
    Text(context.isStale ? context.state.refresh : context.state.summary)
  }
}
