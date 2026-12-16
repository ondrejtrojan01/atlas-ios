import SwiftUI
import WebKit

struct RootView: View {
    @EnvironmentObject var settings: Settings
    var body: some View {
        if settings.configured {
            MainTabs()
        } else {
            SetupView()
        }
    }
}

struct MainTabs: View {
    var body: some View {
        TabView {
            TalkView().tabItem { Label("Atlas", systemImage: "waveform") }
            PanelView().tabItem { Label("Panel", systemImage: "square.grid.2x2") }
            SettingsView().tabItem { Label("Nastavení", systemImage: "gearshape") }
        }
    }
}

// MARK: - Mluvení

struct TalkView: View {
    @EnvironmentObject var e: AtlasEngine

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            VStack(spacing: 18) {
                HStack {
                    Text("Atlas").font(.system(size: 30, weight: .bold))
                    Spacer()
                    if e.continuous {
                        Label("poslouchá", systemImage: "ear")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Theme.accent.opacity(0.18), in: Capsule())
                            .foregroundStyle(Theme.accent)
                    }
                }
                Spacer(minLength: 0)
                Orb(phase: e.phase, level: e.level)
                    .frame(width: 230, height: 230)
                    .contentShape(Circle())
                    .onTapGesture {
                        if e.phase == .off { e.talkOnce() } else if !e.continuous { e.stop() }
                    }
                Text(status).font(.callout).foregroundStyle(Theme.muted)
                VStack(spacing: 10) {
                    if !e.heard.isEmpty { Bubble(text: e.heard, mine: true) }
                    if !e.reply.isEmpty { Bubble(text: e.reply, mine: false) }
                }
                .animation(.easeOut(duration: 0.2), value: e.reply)
                if let err = e.error {
                    Text(err).font(.footnote).foregroundStyle(.red).multilineTextAlignment(.center)
                }
                Spacer(minLength: 0)
                Button {
                    e.toggleContinuous()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: e.continuous ? "stop.fill" : "ear")
                        Text(e.continuous ? "Přestat poslouchat" : "Poslouchej pořád — stačí „Atlasi“")
                    }
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .tint(e.continuous ? Color.red.opacity(0.75) : Theme.accent)
            }
            .padding(20)
        }
    }

    private var status: String {
        switch e.phase {
        case .off: return "Ťukni na kouli a mluv"
        case .listening: return e.continuous ? "Poslouchám — oslov mě „Atlasi“" : "Poslouchám…"
        case .hearing: return "Slyším tě…"
        case .thinking: return "Přemýšlím…"
        case .speaking: return "Mluvím…"
        }
    }
}

struct Bubble: View {
    let text: String
    let mine: Bool
    var body: some View {
        HStack {
            if mine { Spacer(minLength: 40) }
            Text(text)
                .font(.callout)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(mine ? AnyShapeStyle(LinearGradient(colors: [Theme.accent2, Theme.accent],
                                                               startPoint: .topLeading, endPoint: .bottomTrailing))
                                 : AnyShapeStyle(Theme.card),
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .foregroundStyle(.white)
                .lineLimit(6)
            if !mine { Spacer(minLength: 40) }
        }
    }
}

struct Orb: View {
    let phase: AtlasEngine.Phase
    let level: Float
    @State private var pulse = false

    var body: some View {
        let live = (phase == .hearing || phase == .listening) ? CGFloat(level) : 0
        ZStack {
            Circle().fill(color.opacity(0.28)).blur(radius: 34)
                .scaleEffect(pulse ? 1.18 : 0.96)
            Circle().stroke(color.opacity(0.35), lineWidth: 2).scaleEffect(1.14 + live * 0.1)
            Circle().stroke(color.opacity(0.18), lineWidth: 1.5).scaleEffect(1.28 + live * 0.15)
            Circle()
                .fill(RadialGradient(colors: [Color(white: 0.96), color, Color(red: 0.12, green: 0.08, blue: 0.3)],
                                     center: UnitPoint(x: 0.35, y: 0.3), startRadius: 2, endRadius: 170))
                .scaleEffect(1 + live * 0.16 + (phase == .speaking && pulse ? 0.05 : 0))
        }
        .animation(.easeInOut(duration: phase == .thinking ? 0.6 : 1.6).repeatForever(autoreverses: true), value: pulse)
        .animation(.easeOut(duration: 0.12), value: level)
        .animation(.easeInOut(duration: 0.4), value: phase)
        .onAppear { pulse = true }
    }

    private var color: Color {
        switch phase {
        case .off: return Color(red: 0.45, green: 0.38, blue: 0.68)
        case .listening: return Theme.accent
        case .hearing: return Theme.accent2
        case .thinking: return Color(red: 0.9, green: 0.35, blue: 1)
        case .speaking: return Color(red: 0.82, green: 0.64, blue: 1)
        }
    }
}

// MARK: - Panel z PC

struct PanelView: View {
    @EnvironmentObject var settings: Settings
    var body: some View {
        if let url = settings.panelURL {
            WebView(url: url).ignoresSafeArea(edges: .bottom).background(Theme.bg)
        } else {
            Text("Nejdřív se připoj k PC.").foregroundStyle(Theme.muted)
        }
    }
}

struct WebView: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> WKWebView {
        let w = WKWebView()
        w.isOpaque = false
        w.backgroundColor = UIColor(red: 0.043, green: 0.051, blue: 0.071, alpha: 1)
        w.scrollView.backgroundColor = w.backgroundColor
        w.load(URLRequest(url: url))
        return w
    }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

// MARK: - Připojení a nastavení

struct SetupView: View {
    @EnvironmentObject var settings: Settings
    @State private var link = ""
    @State private var msg: String?

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 18) {
                Orb(phase: .off, level: 0).frame(width: 90, height: 90).padding(.bottom, 6)
                Text("Připoj Atlase").font(.system(size: 28, weight: .bold))
                Text("Na PC otevři panel Atlase → Systém → Kopírovat odkaz. Pošli si ho do iPhonu a vlož sem. Musíš mít zapnutý Tailscale.")
                    .foregroundStyle(Theme.muted)
                TextField("http://vesmirnastanice:8766/?k=…", text: $link)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(12)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                HStack {
                    Button("Vložit ze schránky") { link = UIPasteboard.general.string ?? "" }
                        .buttonStyle(.bordered)
                    Spacer()
                    Button("Připojit") {
                        if settings.apply(link: link) {
                            msg = nil
                        } else {
                            msg = "Tohle nevypadá jako odkaz z panelu (chybí ?k=klíč)."
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }
                if let msg { Text(msg).font(.footnote).foregroundStyle(.red) }
                Spacer()
            }
            .padding(24)
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var settings: Settings
    @State private var ping: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Připojení k PC") {
                    LabeledContent("Adresa", value: settings.baseURL)
                    Button("Otestovat spojení") {
                        ping = "Zkouším…"
                        Task { ping = await AtlasClient.ping() ? "PC odpovídá ✅" : "PC neodpovídá. Je zapnuté a máš Tailscale?" }
                    }
                    if let ping { Text(ping).foregroundStyle(Theme.muted) }
                    Button("Připojit znovu (jiný odkaz)", role: .destructive) { settings.token = "" }
                }
                Section("Jak Atlase pouštět") {
                    Text("Tlačítko Akce nebo dvojí ťuknutí na záda: Nastavení → Tlačítko Akce / Zpřístupnění → Klepnutí na zadní stranu → zkratka „Poslouchej v Atlasu“.")
                    Text("V autě: ťukni na Atlase v CarPlay. Poslouchá, dokud neřekneš „konec jízdy“.")
                }
                .font(.callout)
                .foregroundStyle(Theme.muted)
            }
            .navigationTitle("Nastavení")
        }
    }
}
