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
    init() {
        let a = UITabBarAppearance()
        a.configureWithDefaultBackground()
        a.backgroundEffect = UIBlurEffect(style: .systemUltraThinMaterialDark)
        UITabBar.appearance().standardAppearance = a
        UITabBar.appearance().scrollEdgeAppearance = a
    }

    var body: some View {
        TabView {
            TalkView().tabItem { Label("Atlas", systemImage: "circle.hexagongrid.fill") }
            ProgramView().tabItem { Label("Program", systemImage: "calendar") }
            PanelView().tabItem { Label("Panel", systemImage: "square.grid.2x2") }
            SettingsView().tabItem { Label("Nastavení", systemImage: "gearshape") }
        }
    }
}

// MARK: - Hlavní obrazovka

struct TalkView: View {
    @EnvironmentObject var e: AtlasEngine

    var body: some View {
        ZStack {
            Background(color: phaseColor(e.phase))
            VStack(spacing: 0) {
                header
                Spacer(minLength: 8)
                OrbView(phase: e.phase, level: e.level)
                    .frame(width: 280, height: 280)
                    .contentShape(Circle())
                    .onTapGesture {
                        if e.phase == .off || e.phase == .speaking { e.talkOnce() } else if !e.continuous { e.stop() }
                    }
                Text(statusText)
                    .font(.system(.footnote, design: .rounded).weight(.semibold))
                    .textCase(.uppercase)
                    .tracking(1.6)
                    .foregroundStyle(Theme.muted)
                    .padding(.top, 4)
                    .animation(.easeInOut, value: e.phase)
                Spacer(minLength: 12)
                transcript
                if let err = e.error {
                    Label(err, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                        .padding(.top, 10)
                        .onTapGesture { e.error = nil }
                }
                controls
                    .padding(.top, 18)
                    .padding(.bottom, 8)
            }
            .padding(.horizontal, 20)
        }
        .fullScreenCover(isPresented: Binding(get: { e.cameraQuestion != nil },
                                              set: { if !$0 && e.cameraQuestion != nil { e.cameraCancelled() } })) {
            CameraView(onPhoto: { e.sendPhoto($0) }, onCancel: { e.cameraCancelled() })
                .ignoresSafeArea()
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            Text("Atlas")
                .font(.system(size: 30, weight: .bold, design: .rounded))
            Spacer()
            HStack(spacing: 6) {
                Circle()
                    .fill(e.online == true ? Color.green : (e.online == false ? Color.red : Theme.muted))
                    .frame(width: 7, height: 7)
                Text(e.online == true ? "PC připojené" : (e.online == false ? "PC offline" : "Připojuji…"))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(.ultraThinMaterial, in: Capsule())
        }
        .padding(.top, 8)
    }

    @ViewBuilder private var transcript: some View {
        if !e.heard.isEmpty || !e.reply.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                if !e.heard.isEmpty { Line(who: "Ty", text: e.heard, color: Theme.accent2) }
                if !e.reply.isEmpty { Line(who: "Atlas", text: e.reply, color: Theme.accent) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.white.opacity(0.06)))
            .transition(.opacity.combined(with: .move(edge: .bottom)))
        }
    }

    private var controls: some View {
        HStack(alignment: .top) {
            RoundButton(icon: "camera.fill", label: "Ukázat", active: false) {
                e.cameraQuestion = "Co to je? Když je to něco ke koupi, najdi, kde to koupím a za kolik."
            }
            Spacer()
            VStack(spacing: 8) {
                Button {
                    if e.phase == .off { e.talkOnce() } else if e.phase == .speaking { e.talkOnce() } else { e.stop() }
                } label: {
                    ZStack {
                        Circle()
                            .fill(LinearGradient(colors: [Theme.accent2, Theme.accent], startPoint: .topLeading,
                                                 endPoint: .bottomTrailing))
                            .shadow(color: Theme.accent.opacity(0.5), radius: 18, y: 6)
                        Image(systemName: e.phase == .off ? "mic.fill" : (e.phase == .speaking ? "hand.raised.fill" : "stop.fill"))
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .frame(width: 78, height: 78)
                }
                .buttonStyle(.plain)
                Text(e.phase == .off ? "Mluvit" : (e.phase == .speaking ? "Skočit do řeči" : "Stop"))
                    .font(.caption2.weight(.medium)).foregroundStyle(Theme.muted)
            }
            Spacer()
            RoundButton(icon: e.continuous ? "ear.fill" : "ear", label: e.continuous ? "Poslouchá" : "Poslouchat",
                        active: e.continuous) { e.toggleContinuous() }
        }
        .padding(.horizontal, 12)
    }

    private var statusText: String {
        switch e.phase {
        case .off: return "Ťukni a mluv"
        case .listening: return e.continuous ? "Poslouchám · stačí říct Atlasi" : "Poslouchám"
        case .hearing: return "Slyším tě"
        case .thinking: return "Přemýšlím"
        case .speaking: return "Mluvím · skoč mi do řeči"
        }
    }
}

func phaseColor(_ p: AtlasEngine.Phase) -> Color {
    switch p {
    case .off: return Color(red: 0.45, green: 0.45, blue: 0.75)
    case .listening: return Color(red: 0.30, green: 0.78, blue: 1.0)
    case .hearing: return Color(red: 0.42, green: 0.90, blue: 1.0)
    case .thinking: return Color(red: 0.66, green: 0.45, blue: 1.0)
    case .speaking: return Color(red: 0.85, green: 0.50, blue: 1.0)
    }
}

struct Background: View {
    let color: Color
    var body: some View {
        ZStack {
            Theme.bg
            RadialGradient(colors: [color.opacity(0.28), .clear], center: UnitPoint(x: 0.5, y: 0.33),
                           startRadius: 10, endRadius: 420)
                .animation(.easeInOut(duration: 0.8), value: color)
        }
        .ignoresSafeArea()
    }
}

struct Line: View {
    let who: String
    let text: String
    let color: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(who.uppercased())
                .font(.caption2.weight(.bold)).tracking(1.2)
                .foregroundStyle(color)
            Text(text)
                .font(.callout)
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(5)
        }
    }
}

struct RoundButton: View {
    let icon: String
    let label: String
    let active: Bool
    let action: () -> Void
    var body: some View {
        VStack(spacing: 8) {
            Button(action: action) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(active ? .white : Theme.accent)
                    .frame(width: 58, height: 58)
                    .background(active ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.ultraThinMaterial), in: Circle())
                    .overlay(Circle().stroke(Color.white.opacity(0.08)))
            }
            .buttonStyle(.plain)
            Text(label).font(.caption2.weight(.medium)).foregroundStyle(Theme.muted)
        }
        .frame(width: 84)
        .padding(.top, 10)
    }
}

/// Živá koule: dýchá, vlní se podle hlasu, při přemýšlení víří.
struct OrbView: View {
    let phase: AtlasEngine.Phase
    let level: Float

    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                OrbView.draw(ctx: ctx, size: size, t: t, phase: phase, level: Double(level))
            }
        }
    }

    /// "HUD" Atlase: světelné jádro, radiální ekvalizér reagující na hlas, rotující segmenty a obíhající bod.
    static func draw(ctx: GraphicsContext, size: CGSize, t: Double, phase: AtlasEngine.Phase, level: Double) {
        let col = phaseColor(phase)
        let S = Double(min(size.width, size.height))
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        let R = S * 0.42
        func circle(_ r: Double) -> Path {
            Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        }
        func arc(_ r: Double, _ a0: Double, _ a1: Double) -> Path {
            var p = Path()
            p.addArc(center: c, radius: r, startAngle: .radians(a0), endAngle: .radians(a1), clockwise: false)
            return p
        }
        let spd: Double
        switch phase {
        case .off: spd = 0.15
        case .listening, .hearing: spd = 0.4
        case .thinking: spd = 1.6
        case .speaking: spd = 0.8
        }
        let lvl = (phase == .listening || phase == .hearing) ? min(1, level * 1.4) : 0
        let speakLvl = phase == .speaking ? 0.35 + 0.25 * sin(t * 7) * sin(t * 3.1) : 0

        // záře
        ctx.fill(circle(R * 1.2), with: .radialGradient(Gradient(colors: [col.opacity(0.22), col.opacity(0)]),
                                                        center: c, startRadius: 0, endRadius: R * 1.2))
        // vnější tenký kruh s obíhajícím bodem
        ctx.stroke(circle(R * 0.97), with: .color(col.opacity(0.25)), lineWidth: S * 0.003)
        let a = t * spd * 0.7
        for k in 0..<3 {
            let aa = a - Double(k) * 0.06
            let r = S * (0.009 - Double(k) * 0.002)
            let p = CGPoint(x: c.x + cos(aa) * R * 0.97, y: c.y + sin(aa) * R * 0.97)
            ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)),
                     with: .color(.white.opacity([0.9, 0.45, 0.22][k])))
        }
        // rotující segmenty
        let thick = StrokeStyle(lineWidth: S * 0.008, lineCap: .round)
        for i in 0..<3 {
            let st = t * spd + Double(i) * 2 * .pi / 3
            ctx.stroke(arc(R * 0.82, st, st + 62 * .pi / 180), with: .color(col.opacity(0.85)), style: thick)
        }
        let thin = StrokeStyle(lineWidth: S * 0.004, lineCap: .round)
        for i in 0..<4 {
            let st = -t * spd * 0.6 + Double(i) * .pi / 2
            ctx.stroke(arc(R * 0.74, st, st + 40 * .pi / 180), with: .color(col.opacity(0.45)), style: thin)
        }
        // radiální ekvalizér
        let n = 72
        let base = R * 0.56
        let tick = StrokeStyle(lineWidth: S * 0.0045, lineCap: .round)
        for k in 0..<n {
            let ang = Double(k) / Double(n) * 2 * .pi
            var h: Double
            switch phase {
            case .off: h = 0.02
            case .thinking: h = 0.03 + 0.05 * max(0, sin(ang * 2 - t * 4))
            default:
                let wob = 0.5 + 0.5 * sin(ang * 5 + t * 3) * sin(ang * 3 - t * 2)
                h = 0.02 + (0.12 * lvl + 0.10 * speakLvl + 0.02) * wob
            }
            let L = R * h * 1.6
            var p = Path()
            p.move(to: CGPoint(x: c.x + cos(ang) * base, y: c.y + sin(ang) * base))
            p.addLine(to: CGPoint(x: c.x + cos(ang) * (base + L), y: c.y + sin(ang) * (base + L)))
            ctx.stroke(p, with: .color(col.opacity(0.55 + 0.4 * min(1, h * 8))), style: tick)
        }
        // jádro
        let cr = R * 0.30 * (1 + 0.04 * sin(t * 2) + 0.12 * lvl + 0.08 * speakLvl)
        ctx.fill(circle(cr * 2.2), with: .radialGradient(Gradient(colors: [col.opacity(0.55), col.opacity(0)]),
                                                         center: c, startRadius: 0, endRadius: cr * 2.2))
        ctx.fill(circle(cr), with: .radialGradient(
            Gradient(colors: [.white, col.opacity(0.95), col.opacity(0.55)]),
            center: CGPoint(x: c.x - cr * 0.25, y: c.y - cr * 0.3), startRadius: 0, endRadius: cr * 1.1))
    }
}

// MARK: - Program (kalendář)

struct ProgramView: View {
    @State private var events: [CalendarEvent] = []
    @State private var loading = false
    @State private var failed: String?

    var body: some View {
        NavigationStack {
            List {
                if events.isEmpty && !loading {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(failed ?? "Na příštích 14 dní nic v plánu.").font(.headline)
                        Text("Řekni Atlasovi třeba: „Zapiš mi na čtvrtek v deset schůzku s Božíkem v Ohrobci.“ Ráno ti pak sám řekne, co tě čeká.")
                            .font(.callout).foregroundStyle(Theme.muted)
                    }
                    .listRowBackground(Theme.card)
                }
                ForEach(groups) { g in
                    Section(header: Text(dayTitle(g.id))) {
                        ForEach(g.items) { ev in EventRow(ev: ev) }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .navigationTitle("Program")
            .refreshable { await load() }
            .task { await load() }
        }
    }

    private struct DayGroup: Identifiable {
        let id: String
        let items: [CalendarEvent]
    }

    private var groups: [DayGroup] {
        let dict = Dictionary(grouping: events, by: { $0.datum })
        return dict.keys.sorted().map { day in
            DayGroup(id: day, items: (dict[day] ?? []).sorted { ($0.cas ?? "") < ($1.cas ?? "") })
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            events = try await AtlasClient.calendar()
            failed = nil
        } catch {
            failed = error.localizedDescription
        }
    }

    private func dayTitle(_ iso: String) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: iso) else { return iso }
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "Dnes" }
        if cal.isDateInTomorrow(d) { return "Zítra" }
        let out = DateFormatter()
        out.locale = Locale(identifier: "cs_CZ")
        out.dateFormat = "EEEE d. M."
        return out.string(from: d).capitalized
    }
}

struct EventRow: View {
    let ev: CalendarEvent
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .trailing, spacing: 2) {
                Text((ev.cas ?? "").isEmpty ? "celý den" : (ev.cas ?? ""))
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                if let k = ev.konec, !k.isEmpty {
                    Text(k).font(.caption).foregroundStyle(Theme.muted)
                }
            }
            .frame(width: 64, alignment: .trailing)
            RoundedRectangle(cornerRadius: 2).fill(Theme.accent).frame(width: 3)
            VStack(alignment: .leading, spacing: 3) {
                Text(ev.co).font(.body.weight(.medium))
                let meta = [ev.s_kym, ev.kde].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                if !meta.isEmpty { Text(meta).font(.footnote).foregroundStyle(Theme.muted) }
                if let p = ev.poznamka, !p.isEmpty { Text(p).font(.footnote).foregroundStyle(Theme.muted) }
            }
        }
        .padding(.vertical, 4)
        .listRowBackground(Theme.card)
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
            Background(color: Theme.accent)
            VStack(spacing: 22) {
                Spacer()
                OrbView(phase: .off, level: 0).frame(width: 170, height: 170)
                VStack(spacing: 8) {
                    Text("Atlas").font(.system(size: 34, weight: .bold, design: .rounded))
                    Text("Propoj appku se svým PC")
                        .foregroundStyle(Theme.muted)
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("Na PC otevři panel Atlase → Systém → Kopírovat odkaz a pošli si ho sem. V iPhonu musí běžet Tailscale.")
                        .font(.footnote).foregroundStyle(Theme.muted)
                    TextField("http://vesmirnastanice:8766/?k=…", text: $link)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.callout.monospaced())
                        .padding(14)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
                    HStack {
                        Button {
                            link = UIPasteboard.general.string ?? ""
                        } label: {
                            Label("Vložit", systemImage: "doc.on.clipboard")
                        }
                        .buttonStyle(.bordered)
                        Spacer()
                        Button {
                            msg = settings.apply(link: link) ? nil : "Tohle nevypadá jako odkaz z panelu (chybí ?k=klíč)."
                        } label: {
                            Text("Připojit").frame(width: 120)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    if let msg { Text(msg).font(.footnote).foregroundStyle(.orange) }
                }
                .padding(18)
                .background(Theme.card.opacity(0.7), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                Spacer()
            }
            .padding(22)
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
                        Task { ping = await AtlasClient.ping() ? "PC odpovídá" : "PC neodpovídá. Je zapnuté a máš Tailscale?" }
                    }
                    if let ping { Text(ping).foregroundStyle(Theme.muted) }
                    Button("Připojit znovu (jiný odkaz)", role: .destructive) { settings.token = "" }
                }
                Section("Poslouchání") {
                    Toggle("Poslouchat hned po otevření", isOn: $settings.autoListen)
                }
                Section("Jak Atlase pouštět") {
                    Text("Tlačítko Akce nebo dvojí ťuknutí na záda: Nastavení → Tlačítko Akce / Zpřístupnění → Klepnutí na zadní stranu → zkratka „Poslouchej v Atlasu“.")
                    Text("V autě úplně bez rukou: Zkratky → Automatizace → CarPlay → Připojí se → Spustit okamžitě → akce „Poslouchej (Atlas)“.")
                    Text("Do řeči mu můžeš kdykoli skočit – stačí začít mluvit.")
                }
                .font(.callout)
                .foregroundStyle(Theme.muted)
                Section("O aplikaci") {
                    LabeledContent("Verze", value: "\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] ?? "") (\(Bundle.main.infoDictionary?["CFBundleVersion"] ?? ""))")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .navigationTitle("Nastavení")
        }
    }
}
