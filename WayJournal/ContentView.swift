import SwiftUI

struct ContentView: View {
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "car.side")
                .font(.system(size: 44, weight: .light))
                .accessibilityHidden(true)
            Text("Way Journal")
                .font(.largeTitle.weight(.semibold))
            Text("原生 iOS 版正在构建中")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(32)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .padding()
    }
}

#Preview {
    ContentView()
}
