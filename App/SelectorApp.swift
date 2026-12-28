import SwiftUI

@main struct SelectorResearchApp: App {
    init() {
        setenv("LSW_EXPERIMENT_VECTOR", "1", 1)
        setenv("LSW_RESEARCH_MATTE", "1", 1)
    }
    var body: some Scene { WindowGroup { SelectorScreen() } }
}

private struct SelectorScreen: View {
    @State private var selected: DirectorEdition?
    private func cover(_ edition: DirectorEdition) -> String {
        switch edition {
        case .nabiscoRitz: return "cover-nabisco"
        case .nabiscoFunFruits: return "cover-funfruits"
        case .nabiscoCandy: return "cover-candy"
        case .miniMini: return "cover-mini"
        case .candyClassic: return "cover-classic"
        case .candyOpen: return "cover-open"
        }
    }
    var body: some View {
        ZStack {
            LinearGradient(colors: [.init(red: 0.08, green: 0.04, blue: 0.16), .init(red: 0.24, green: 0.06, blue: 0.30)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            if let edition = selected {
                GeometryReader { geometry in
                    ZStack(alignment: .topLeading) {
                        GeometryReader { backdrop in
                            if let path = Bundle.main.path(forResource: cover(edition), ofType: "png"),
                               let bitmap = UIImage(contentsOfFile: path) {
                                Image(uiImage: bitmap).resizable().scaledToFill()
                                    .frame(width: backdrop.size.width, height: backdrop.size.height)
                                    .clipped().blur(radius: 20)
                                    .overlay(Color.black.opacity(0.55))
                                    .allowsHitTesting(false)
                            } else {
                                Color.black.allowsHitTesting(false)
                            }
                        }.ignoresSafeArea()
                        DirectorGameView(edition: edition).id(edition.id)
                            .frame(width: geometry.size.width, height: geometry.size.height)
                            .ignoresSafeArea()
                        Button { selected = nil } label: {
                            Image(systemName: "chevron.left").font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.white).padding(12)
                                .background(.black.opacity(0.65), in: Circle())
                        }.accessibilityLabel("Games").accessibilityIdentifier("games-back")
                            .padding(.leading, max(8, geometry.safeAreaInsets.leading))
                            .padding(.top, max(8, geometry.safeAreaInsets.top))
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                }.ignoresSafeArea().statusBarHidden(true)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text("MINI GOLF").font(.system(size: 40, weight: .black, design: .rounded)).foregroundStyle(.white)
                        Text("PICK A COURSE").font(.subheadline.bold()).tracking(2).foregroundStyle(.yellow)
                        ForEach(DirectorEdition.allCases) { edition in
                            Button { selected = edition } label: {
                                HStack(spacing: 14) {
                                    Group {
                                        if let path = Bundle.main.path(forResource: cover(edition), ofType: "png"), let bitmap = UIImage(contentsOfFile: path) {
                                            Image(uiImage: bitmap).resizable().scaledToFill()
                                        } else { Color.white.opacity(0.08) }
                                    }.frame(width: 110, height: 76).clipped().clipShape(RoundedRectangle(cornerRadius: 11))
                                    Text(edition.title).font(.headline).foregroundStyle(.white)
                                    Spacer(minLength: 0)
                                    Image(systemName: "chevron.right").foregroundStyle(.yellow)
                                }.padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.white.opacity(0.15), in: RoundedRectangle(cornerRadius: 16))
                            }.buttonStyle(.plain).accessibilityIdentifier("edition-\(edition.id)")
                        }
                    }.padding(24).frame(maxWidth: 760, alignment: .leading)
                }.accessibilityIdentifier("edition-selector")
            }
        }
    }
}
