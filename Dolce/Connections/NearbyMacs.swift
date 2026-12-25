import SwiftUI

struct NearbyMacs: View {
    let addresses: [SavedMac.Address]
    let setUp: (SavedMac.Address) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("On Your Network")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.bottom, 8)
                .accessibilityAddTraits(.isHeader)
            ForEach(addresses, id: \.self) { address in
                Button { setUp(address) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "macbook").foregroundStyle(.secondary)
                        Text(address.displayName).foregroundStyle(Color.primary).lineLimit(1)
                        Spacer(minLength: 0)
                        Text("Set Up").fontWeight(.semibold).foregroundStyle(.tint)
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 52)
                    .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 14))
                    .contentShape(.rect(cornerRadius: 14))
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel("Set up \(address.displayName)")
                .padding(.bottom, 8)
            }
        }
    }
}
