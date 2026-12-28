import Charts
import SwiftUI
import UIKit

// Interface de « Mes trucs », par-dessus HuaSideload (AGPL-3.0).
// Style des applis d'Apple : couleurs du systeme, clair ou sombre selon l'iPhone, et le verre seulement sur ce qui se touche.
// L'ecran d'origine reste accessible en entier dans Reglages > Connexion avancee.

// MARK: - Style

extension View {
    /// Verre liquide sur iOS 26, bouton normal avant.
    @ViewBuilder func boutonVerre(plein: Bool = false) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            if plein { buttonStyle(.glassProminent) } else { buttonStyle(.glass) }
        } else {
            boutonClassique(plein: plein)
        }
        #else
        boutonClassique(plein: plein)
        #endif
    }

    @ViewBuilder func boutonClassique(plein: Bool) -> some View {
        if plein { buttonStyle(.borderedProminent).buttonBorderShape(.capsule) } else { buttonStyle(.bordered).buttonBorderShape(.capsule) }
    }
}

/// Fond de l'appli Sante : une lueur douce en haut, puis le gris du systeme.
private struct Fond: View {
    let couleur: Color

    var body: some View {
        ZStack(alignment: .top) {
            Color(.systemGroupedBackground)
            LinearGradient(colors: [couleur.opacity(0.38), couleur.opacity(0.10), .clear], startPoint: .top, endPoint: .bottom).frame(height: 380)
        }
        .ignoresSafeArea()
    }
}

private struct Carte<Contenu: View>: View {
    @ViewBuilder var contenu: Contenu

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { contenu }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 24, style: .continuous))
    }
}

/// La premiere ligne d'une carte : icone et nom en couleur, heure en gris, comme dans Sante.
private struct Entete: View {
    let titre: String
    let icone: String
    let couleur: Color
    var detail: String?
    var fleche = false

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icone)
            Text(titre)
            Spacer()
            if let detail { Text(detail).font(.footnote).fontWeight(.regular).foregroundStyle(Color.secondary) }
            if fleche { Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Color(.tertiaryLabel)) }
        }
        .font(.subheadline.weight(.semibold)).foregroundStyle(couleur)
    }
}

/// « 72 bpm » : chiffre en gras arrondi, unite en gris.
private struct Valeur: View {
    let nombre: String
    var unite = ""
    var taille: Font = .title

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(nombre).font(taille.weight(.semibold)).fontDesign(.rounded).monospacedDigit()
            Text(unite).font(.subheadline.weight(.semibold)).fontDesign(.rounded).foregroundStyle(.secondary)
        }
    }
}

/// « 7 h 24 min »
private struct Duree: View {
    let minutes: Int
    var taille: Font = .title

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Valeur(nombre: "\(minutes / 60)", unite: "h", taille: taille)
            Valeur(nombre: "\(minutes % 60)", unite: "min", taille: taille)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("\(minutes / 60) heures \(minutes % 60) minutes")
    }
}

private struct Page<Contenu: View>: View {
    let titre: String
    let couleur: Color
    @ViewBuilder var contenu: Contenu

    var body: some View {
        ScrollView {
            VStack(spacing: 12) { contenu }.padding(.horizontal, 16).padding(.bottom, 32)
        }
        .background { Fond(couleur: couleur) }
        .navigationTitle(titre)
    }
}

private struct Avis: View {
    let texte: String?

    var body: some View {
        if let texte {
            Label { Text(texte).foregroundStyle(.primary) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                .font(.subheadline).frame(maxWidth: .infinity, alignment: .leading).padding(16)
                .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 24, style: .continuous))
        }
    }
}

/// Une ligne de liste avec la petite icone carree en couleur de l'appli Reglages.
private struct Ligne: View {
    let titre: String
    let icone: String
    let couleur: Color
    var detail: String?

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icone).font(.system(size: 15, weight: .medium)).foregroundStyle(.white).frame(width: 30, height: 30)
                .background(couleur.gradient, in: .rect(cornerRadius: 7, style: .continuous))
            Text(titre).foregroundStyle(.primary)
            Spacer()
            if let detail { Text(detail).foregroundStyle(.secondary) }
        }
        .accessibilityElement(children: .combine)
    }
}

extension PhaseSommeil {
    var couleur: Color {
        switch self {
        case .eveille: return .orange
        case .paradoxal: return .cyan
        case .leger: return .blue
        case .profond: return .indigo
        }
    }
}

// MARK: - Racine

struct MonAppli: View {
    @StateObject private var link = WatchLink()

    init() {
        // Le numero de compte est dans le trousseau et survit a une reinstallation, pas l'interrupteur qui le fait envoyer.
        // Sans lui la montre refuse tout (100004). S'il a ete coupe expres, la cle existe et on n'y touche pas.
        let reglages = UserDefaults.standard
        if reglages.object(forKey: WatchLink.pairingSetupKey) == nil, !WatchLink.huaweiAccountId.isEmpty {
            reglages.set(true, forKey: WatchLink.pairingSetupKey)
        }
    }

    var body: some View {
        Group {
            if let outils = link.features.lazy.compactMap({ $0 as? OutilsFeature }).first {
                #if targetEnvironment(simulator)
                if let page = ProcessInfo.processInfo.environment["APERCU"] {
                    Apercu(link: link, outils: outils, page: page)
                } else {
                    Onglets(link: link, outils: outils)
                }
                #else
                Onglets(link: link, outils: outils)
                #endif
            } else {
                ContentView(link: link)
            }
        }
        .environment(\.locale, Locale(identifier: "fr_FR"))
    }
}

private struct Onglets: View {
    @ObservedObject var link: WatchLink
    @ObservedObject var outils: OutilsFeature
    @State private var avance = false
    @State var onglet = 0

    var body: some View {
        TabView(selection: $onglet) {
            NavigationStack { Resume(link: link, outils: outils, avance: $avance, onglet: $onglet) }
                .tabItem { Label("Résumé", systemImage: "heart.text.square.fill") }.tag(0)
            NavigationStack { Sante(link: link, outils: outils) }
                .tabItem { Label("Santé", systemImage: "heart.fill") }.tag(1)
            NavigationStack { Fonctions(link: link, outils: outils) }
                .tabItem { Label("Fonctions", systemImage: "square.grid.2x2.fill") }.tag(2)
            NavigationStack { Reglages(link: link, outils: outils, avance: $avance) }
                .tabItem { Label("Réglages", systemImage: "gear") }.tag(3)
        }
        .onChange(of: link.isPaired, initial: true) { _, relie in if relie { link.loadHealth() } }
        .sheet(isPresented: $avance) { ContentView(link: link) }
        .fullScreenCover(isPresented: Binding(get: { outils.telephoneSonne }, set: { if !$0 { outils.arreterSonnerie(prevenir: true) } })) {
            VStack(spacing: 24) {
                Spacer()
                Image(systemName: "iphone.radiowaves.left.and.right").font(.system(size: 72)).foregroundStyle(.tint)
                Text("Ta montre cherche cet iPhone").font(.title2.bold()).multilineTextAlignment(.center)
                Spacer()
                Button { outils.arreterSonnerie(prevenir: true) } label: { Text("Trouvé").font(.headline).frame(maxWidth: .infinity) }
                    .controlSize(.extraLarge).boutonVerre(plein: true)
            }
            .padding(28)
        }
    }
}

// MARK: - Resume

private struct Resume: View {
    @ObservedObject var link: WatchLink
    @ObservedObject var outils: OutilsFeature
    @Binding var avance: Bool
    @Binding var onglet: Int

    private var coeur: HealthData.Sample? { link.healthSamples.last { ($0.heartRate ?? 0) > 0 && ($0.heartRate ?? 255) < 250 } }
    private var oxygene: HealthData.Sample? { link.healthSamples.last { (70...100).contains($0.spo2 ?? 0) } }
    private func heure(_ date: Date?) -> String? { date?.formatted(date: .omitted, time: .shortened) }

    var body: some View {
        Page(titre: "Résumé", couleur: .pink) {
            montre
            if !link.isPaired { Connexion(link: link, avance: $avance) }
            if link.isPaired, outils.compteRefuse || !link.compteEnvoye {
                Button { onglet = 3 } label: {
                    Carte {
                        Entete(titre: "Compte Huawei à remettre", icone: "exclamationmark.triangle.fill", couleur: .orange, fleche: true)
                        Text("Sans lui, la montre refuse presque tout. Touche ici pour ouvrir Réglages.").font(.subheadline)
                            .foregroundStyle(.primary).multilineTextAlignment(.leading)
                    }
                }
                .buttonStyle(.plain)
            }
            activite
            NavigationLink { PageSommeil(outils: outils) } label: { sommeil }.buttonStyle(.plain)
            Button { onglet = 1 } label: {
                Carte {
                    Entete(titre: "Cœur", icone: "heart.fill", couleur: .pink, detail: heure(coeur?.time), fleche: true)
                    Valeur(nombre: coeur?.heartRate.map(String.init) ?? "–", unite: "bpm")
                }
            }
            .buttonStyle(.plain)
            Button { onglet = 1 } label: {
                Carte {
                    Entete(titre: "Oxygène dans le sang", icone: "lungs.fill", couleur: .teal, detail: heure(oxygene?.time), fleche: true)
                    Valeur(nombre: oxygene?.spo2.map(String.init) ?? "–", unite: "%")
                }
            }
            .buttonStyle(.plain)
            Avis(texte: outils.message ?? link.healthError)
        }
        .refreshable {
            link.loadHealth()
            outils.faire { try await outils.lireSommeil() }
        }
    }

    private var montre: some View {
        Carte {
            HStack(spacing: 14) {
                Image(systemName: "applewatch").font(.system(size: 38, weight: .light)).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text((link.connectedName ?? "Ma montre").replacingOccurrences(of: "HUAWEI ", with: "").capitalized).font(.headline).lineLimit(1)
                    Text(link.isPaired ? "Connectée" : link.isConnecting ? "Connexion…" : "Non connectée").font(.subheadline)
                        .foregroundStyle(link.isPaired ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary))
                }
                Spacer()
                if let pile = link.battery {
                    HStack(spacing: 5) {
                        Text("\(pile) %").font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
                        Image(systemName: "battery.\(pile > 87 ? 100 : pile > 62 ? 75 : pile > 37 ? 50 : pile > 12 ? 25 : 0)percent").font(.title3)
                            .symbolRenderingMode(.palette).foregroundStyle(pile > 20 ? .green : .red, .secondary)
                    }
                    .accessibilityElement(children: .ignore).accessibilityLabel("Batterie \(pile) %")
                }
            }
        }
    }

    private var activite: some View {
        let t = link.healthTotals
        let calories = t.map { $0.calories >= 10_000 ? $0.calories / 1000 : $0.calories } ?? 0
        let km = Double(t?.distance ?? 0) / 1000
        return Carte {
            Entete(titre: "Activité", icone: "flame.fill", couleur: .orange, detail: "Aujourd’hui")
            HStack(spacing: 24) {
                ZStack {
                    Anneau(part: Double(t?.steps ?? 0) / 10_000, couleur: .green)
                    Anneau(part: Double(calories) / 500, couleur: .pink).padding(15)
                    Anneau(part: km / 7, couleur: .cyan).padding(30)
                }
                .frame(width: 108, height: 108).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    mesure("Pas", (t?.steps ?? 0).formatted(), "", .green)
                    mesure("Énergie", "\(calories)", "kcal", .pink)
                    mesure("Distance", km.formatted(.number.precision(.fractionLength(1))), "km", .cyan)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func mesure(_ nom: String, _ valeur: String, _ unite: String, _ couleur: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(nom).font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(valeur).font(.title3.weight(.semibold)).monospacedDigit()
                Text(unite).font(.footnote.weight(.semibold))
            }
            .fontDesign(.rounded).foregroundStyle(couleur)
        }
        .accessibilityElement(children: .combine)
    }

    private var sommeil: some View {
        Carte {
            Entete(titre: "Sommeil", icone: "bed.double.fill", couleur: .indigo, detail: heure(outils.nuits.first?.fin), fleche: true)
            if let nuit = outils.nuits.first {
                Duree(minutes: nuit.minutesDormies)
                BarrePhases(nuit: nuit)
            } else {
                Text(outils.sommeilLu ? "Pas encore de nuit enregistrée" : link.isPaired ? "Lecture de la montre…" : "Montre non connectée")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct Anneau: View {
    let part: Double
    let couleur: Color

    var body: some View {
        ZStack {
            Circle().stroke(couleur.opacity(0.2), lineWidth: 12)
            Circle().trim(from: 0, to: min(max(part, 0.001), 1)).stroke(couleur.gradient, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(6).animation(.smooth, value: part)
    }
}

/// La nuit en une ligne de couleurs.
private struct BarrePhases: View {
    let nuit: Nuit

    var body: some View {
        GeometryReader { zone in
            let total = max(1, nuit.fin.timeIntervalSince(nuit.debut))
            HStack(spacing: 0) {
                ForEach(nuit.morceaux) { m in
                    (m.phase?.couleur ?? .indigo).frame(width: zone.size.width * m.fin.timeIntervalSince(m.debut) / total)
                }
            }
        }
        .frame(height: 10).clipShape(.capsule).accessibilityHidden(true)
    }
}

private struct Connexion: View {
    @ObservedObject var link: WatchLink
    @Binding var avance: Bool

    var body: some View {
        VStack(spacing: 10) {
            if link.connectedName != nil, link.hasSavedPairing {
                Button { link.pair() } label: { Text("Se relier à la montre").frame(maxWidth: .infinity) }
                    .boutonVerre(plein: true).disabled(!link.huaweiChannelReady || link.busy != nil)
            } else if link.connectedName == nil {
                Button { link.startScan() } label: { Text(link.isScanning ? "Recherche…" : "Chercher ma montre").frame(maxWidth: .infinity) }
                    .boutonVerre(plein: true).disabled(link.isScanning)
                ForEach(link.devices.filter(\.looksHuawei)) { appareil in
                    Button { link.connect(appareil) } label: { Label(appareil.name, systemImage: "applewatch").frame(maxWidth: .infinity) }.boutonVerre()
                }
            }
            Button { avance = true } label: { Text("Connexion avancée").frame(maxWidth: .infinity) }.boutonVerre()
        }
        .controlSize(.large)
    }
}

// MARK: - Sante

private struct Sante: View {
    @ObservedObject var link: WatchLink
    @ObservedObject var outils: OutilsFeature

    private struct Point: Identifiable {
        let id: Int
        let heure: Date
        let valeur: Int
        let suite: Int
    }

    /// Un trou de plus de 15 minutes coupe la courbe : la montre n'etait pas au poignet.
    private func points(_ valeur: (HealthData.Sample) -> Int?) -> [Point] {
        var liste: [Point] = [], suite = 0
        for mesure in link.healthSamples {
            guard let v = valeur(mesure) else { continue }
            if let avant = liste.last, mesure.time.timeIntervalSince(avant.heure) > 900 { suite += 1 }
            liste.append(Point(id: liste.count, heure: mesure.time, valeur: v, suite: suite))
        }
        return liste
    }

    var body: some View {
        let coeur = points { m in m.heartRate.flatMap { $0 > 0 && $0 < 250 ? $0 : nil } }
        let oxygene = points { m in m.spo2.flatMap { (70...100).contains($0) ? $0 : nil } }
        Page(titre: "Santé", couleur: .indigo) {
            NavigationLink { PageSommeil(outils: outils) } label: {
                Carte {
                    Entete(titre: "Sommeil", icone: "bed.double.fill", couleur: .indigo, fleche: true)
                    if let nuit = outils.nuits.first {
                        Duree(minutes: nuit.minutesDormies)
                        BarrePhases(nuit: nuit)
                    } else {
                        Text("Pas encore de nuit").foregroundStyle(.secondary)
                    }
                }
            }
            .buttonStyle(.plain)
            direct
            courbe("Fréquence cardiaque", "heart.fill", .pink, coeur, "bpm")
            courbe("Oxygène dans le sang", "lungs.fill", .teal, oxygene, "%")
            NavigationLink { PageSport(outils: outils) } label: {
                Carte {
                    Entete(titre: "Séances", icone: "figure.run", couleur: .green, fleche: true)
                    Text("Sport des 30 derniers jours").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)
            Avis(texte: link.healthError)
        }
        .refreshable { link.loadHealth() }
    }

    private var direct: some View {
        Carte {
            Entete(titre: "Cœur en direct", icone: "waveform.path.ecg", couleur: .pink)
            HStack {
                Image(systemName: "heart.fill").font(.largeTitle).foregroundStyle(.pink).symbolEffect(.bounce, value: link.heartBeatCount)
                Valeur(nombre: link.heartRate.map(String.init) ?? "–", unite: "bpm", taille: .largeTitle)
                    .contentTransition(.numericText()).animation(.default, value: link.heartRate)
                Spacer()
                Button(link.heartStreaming ? "Arrêter" : "Mesurer") { link.setHeartStreaming(!link.heartStreaming) }
                    .boutonVerre(plein: !link.heartStreaming).tint(.pink).disabled(!link.isPaired)
            }
        }
    }

    @ViewBuilder private func courbe(_ titre: String, _ icone: String, _ couleur: Color, _ liste: [Point], _ unite: String) -> some View {
        Carte {
            Entete(titre: titre, icone: icone, couleur: couleur, detail: "24 h")
            if let mini = liste.map(\.valeur).min(), let maxi = liste.map(\.valeur).max() {
                Valeur(nombre: mini == maxi ? "\(mini)" : "\(mini)–\(maxi)", unite: unite)
                Chart(liste) { point in
                    if unite == "%" {
                        PointMark(x: .value("Heure", point.heure), y: .value(unite, point.valeur)).foregroundStyle(couleur).symbolSize(22)
                    } else {
                        LineMark(x: .value("Heure", point.heure), y: .value(unite, point.valeur), series: .value("Suite", point.suite))
                            .foregroundStyle(couleur).interpolationMethod(.monotone)
                    }
                }
                .chartYScale(domain: max(0, mini - 5)...(unite == "%" ? 100 : maxi + 5))
                .chartXAxis { AxisMarks(values: .stride(by: .hour, count: 6)) { _ in AxisGridLine(); AxisValueLabel(format: .dateTime.hour()) } }
                .frame(height: 140)
            } else {
                Text(link.healthLoading ? "Lecture de la montre…" : "Pas encore de mesure").foregroundStyle(.secondary)
            }
        }
    }
}

private struct PageSommeil: View {
    @ObservedObject var outils: OutilsFeature
    @State private var choisie: Date?

    private var nuit: Nuit? { outils.nuits.first { $0.id == choisie } ?? outils.nuits.first }

    var body: some View {
        Page(titre: "Sommeil", couleur: .indigo) {
            Avis(texte: outils.message)
            if let nuit {
                if outils.nuits.count > 1 {
                    Picker("Nuit", selection: Binding(get: { nuit.id }, set: { choisie = $0 })) {
                        ForEach(outils.nuits.prefix(7).reversed()) { n in
                            Text(n.fin.formatted(.dateTime.weekday(.abbreviated).locale(Locale(identifier: "fr_FR")))).tag(n.id)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                Carte {
                    Text("TEMPS DE SOMMEIL").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Duree(minutes: nuit.minutesDormies, taille: .largeTitle)
                    Text(nuit.debut.formatted(.dateTime.day().month(.wide).locale(Locale(identifier: "fr_FR"))) + ", de "
                         + nuit.debut.formatted(date: .omitted, time: .shortened) + " à " + nuit.fin.formatted(date: .omitted, time: .shortened))
                        .font(.subheadline).foregroundStyle(.secondary)
                    if nuit.detaillee { graphique(nuit) }
                }
                if nuit.detaillee {
                    Carte {
                        ForEach(PhaseSommeil.allCases) { phase in
                            HStack {
                                Circle().fill(phase.couleur).frame(width: 10, height: 10)
                                Text(phase.nom)
                                Spacer()
                                Duree(minutes: nuit.minutes(phase), taille: .headline)
                            }
                            if phase != .profond { Divider() }
                        }
                    }
                } else {
                    Text("Ta montre n’a donné que les heures de cette nuit, sans les phases. Active « Sommeil détaillé » dans Capteurs.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if nuit.score != nil || nuit.coeur != nil || nuit.oxygene != nil || nuit.respiration != nil {
                    Carte {
                        if let v = nuit.score { detail("Score de la nuit", "\(v)", "sur 100") }
                        if let v = nuit.coeur { detail("Cœur moyen", "\(v)", "bpm") }
                        if let v = nuit.oxygene { detail("Oxygène moyen", "\(v)", "%") }
                        if let v = nuit.respiration { detail("Respiration", "\(v)", "par min") }
                    }
                }
            } else if outils.occupe {
                ProgressView("Lecture de la montre…").padding(60)
            } else {
                ContentUnavailableView("Pas encore de nuit", systemImage: "bed.double.fill", description: Text("Dors avec la montre au poignet, puis reviens ici."))
            }
        }
        .toolbar { Button("Actualiser", systemImage: "arrow.clockwise") { outils.faire { try await outils.lireSommeil() } }.disabled(outils.occupe) }
        .onAppear { if !outils.sommeilLu { outils.faire { try await outils.lireSommeil() } } }
    }

    private func graphique(_ nuit: Nuit) -> some View {
        Chart(nuit.morceaux.filter { $0.phase != nil }) { m in
            BarMark(xStart: .value("Début", m.debut), xEnd: .value("Fin", m.fin), y: .value("Phase", m.phase?.nom ?? ""), height: .fixed(24))
                .foregroundStyle(m.phase?.couleur ?? .indigo).cornerRadius(5)
        }
        .chartYScale(domain: PhaseSommeil.allCases.map(\.nom))
        .chartXScale(domain: nuit.debut...nuit.fin)
        .chartXAxis { AxisMarks(values: .stride(by: .hour, count: 2)) { _ in AxisGridLine(); AxisValueLabel(format: .dateTime.hour()) } }
        .frame(height: 190).padding(.top, 6)
    }

    private func detail(_ nom: String, _ valeur: String, _ unite: String) -> some View {
        HStack {
            Text(nom)
            Spacer()
            Valeur(nombre: valeur, unite: unite, taille: .headline)
        }
    }
}

private struct PageSport: View {
    @ObservedObject var outils: OutilsFeature

    var body: some View {
        Page(titre: "Séances", couleur: .green) {
            Avis(texte: outils.message)
            if outils.seances.isEmpty {
                if outils.occupe { ProgressView().padding(60) } else if outils.seancesLues {
                    ContentUnavailableView("Aucune séance", systemImage: "figure.run", description: Text("Rien sur la montre ces 30 derniers jours."))
                }
            }
            ForEach(outils.seances) { s in
                Carte {
                    HStack(spacing: 14) {
                        Image(systemName: s.icone).font(.title2).foregroundStyle(.green).frame(width: 48, height: 48).background(.green.opacity(0.18), in: .circle)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.nom).font(.headline)
                            Text(detail(s)).font(.title3.weight(.semibold)).fontDesign(.rounded).monospacedDigit().foregroundStyle(.green)
                        }
                        Spacer(minLength: 0)
                        Text(s.debut.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "fr_FR")))).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .onAppear { if !outils.seancesLues { lire() } }
        .toolbar { Button("Actualiser", systemImage: "arrow.clockwise", action: lire).disabled(outils.occupe) }
    }

    private func lire() { outils.faire { try await outils.lireSeances() } }

    private func detail(_ s: Seance) -> String {
        if let d = s.distance, d > 0 { return (Double(d) / 1000).formatted(.number.precision(.fractionLength(2))) + " km · \(s.minutes) min" }
        if let c = s.calories, c > 0 { return "\(s.minutes) min · \(c) kcal" }
        return "\(s.minutes) min"
    }
}

private struct PageCapteurs: View {
    @ObservedObject var outils: OutilsFeature

    var body: some View {
        List {
            if let texte = outils.message { Section { Label(texte, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange) } }
            Section {
                ForEach(outils.capteurs) { capteur in
                    Toggle(isOn: Binding(get: { outils.etat(capteur) ?? false }, set: { actif in outils.faire { try await outils.regler(capteur, actif) } })) {
                        Ligne(titre: capteur.titre, icone: capteur.icone, couleur: capteur == .coeur ? .pink : capteur == .oxygene ? .teal : .indigo)
                    }
                    .disabled(outils.occupe)
                }
            } footer: {
                Text("La montre ne dit pas ses réglages actuels : tu vois ici ce que cette appli lui a envoyé.")
            }
            Section {
                Picker(selection: Binding(get: { outils.alerteCoeur }, set: { bpm in outils.faire { try await outils.reglerAlerte(bpm) } })) {
                    Text("Non").tag(0)
                    ForEach(Array(stride(from: 100, through: 150, by: 10)), id: \.self) { Text("\($0) bpm").tag($0) }
                } label: {
                    Ligne(titre: "Alerte cœur rapide", icone: "bell.badge.fill", couleur: .red)
                }
                .disabled(outils.occupe)
            } footer: {
                Text("Ce n’est pas un appareil médical.")
            }
        }
        .navigationTitle("Capteurs")
    }
}

// MARK: - Fonctions

private struct Fonctions: View {
    @ObservedObject var link: WatchLink
    @ObservedObject var outils: OutilsFeature

    var body: some View {
        List {
            if !link.isPaired { Section { Text("Connecte d’abord ta montre dans Résumé.").foregroundStyle(.secondary) } }
            Section {
                NavigationLink { PageReveils(outils: outils) } label: { Ligne(titre: "Réveils", icone: "alarm.fill", couleur: .orange) }
                NavigationLink { PageMeteo(outils: outils) } label: {
                    Ligne(titre: "Météo", icone: "cloud.sun.fill", couleur: .blue, detail: outils.meteo.map { "\(Int($0.current.temperature_2m.rounded()))°" })
                }
                NavigationLink { liste("Message") { NotificationSection(link: link) } } label: { Ligne(titre: "Message", icone: "message.fill", couleur: .green) }
            }
            Section {
                NavigationLink { liste("Musique") { MusicSection(link: link) } } label: { Ligne(titre: "Musique", icone: "music.note", couleur: .pink) }
                NavigationLink { liste("Haut-parleur") { WatchSpeakerSection(speaker: link.speaker) } } label: {
                    Ligne(titre: "Haut-parleur", icone: "speaker.wave.2.fill", couleur: .red)
                }
            }
            Section {
                NavigationLink { liste("Applis et cadrans") { InstallTab(link: link, filmMode: false, hiddenApps: []) } } label: {
                    Ligne(titre: "Applis et cadrans", icone: "square.and.arrow.down.fill", couleur: .indigo)
                }
                NavigationLink { PageCapteurs(outils: outils) } label: { Ligne(titre: "Capteurs", icone: "heart.fill", couleur: .pink) }
                NavigationLink { PageSport(outils: outils) } label: { Ligne(titre: "Séances", icone: "figure.run", couleur: .green) }
            }
            Section {
                Button { outils.faire { try await outils.trouverMontre() } } label: {
                    Ligne(titre: outils.montreSonne ? "Arrêter la sonnerie" : "Faire sonner ma montre", icone: "bell.and.waves.left.and.right.fill", couleur: .green)
                }
            } footer: {
                if let texte = outils.message { Text(texte) }
            }
        }
        .navigationTitle("Fonctions")
        .disabled(!link.isPaired)
    }

    private func liste<C: View>(_ titre: String, @ViewBuilder _ contenu: () -> C) -> some View {
        List { contenu() }.navigationTitle(titre).navigationBarTitleDisplayMode(.inline)
    }
}

private struct PageReveils: View {
    @ObservedObject var outils: OutilsFeature
    @State private var edite: Reveil?

    var body: some View {
        List {
            if let texte = outils.message { Label(texte, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
            ForEach(outils.reveils) { r in
                HStack {
                    Button { edite = r } label: {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(r.horaire).font(.system(size: 54, weight: .light)).monospacedDigit()
                            Text("\(r.nom), \(r.repetition.lowercased())").font(.subheadline)
                        }
                        .foregroundStyle(r.actif ? .primary : .secondary).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    Toggle("Actif", isOn: Binding(get: { r.actif }, set: { actif in
                        var change = r
                        change.actif = actif
                        outils.faire { [change] in try await outils.enregistrer(change) }
                    }))
                    .labelsHidden().disabled(outils.occupe)
                }
                .swipeActions { Button("Supprimer", role: .destructive) { outils.faire { try await outils.supprimer(r) } } }
            }
        }
        .listStyle(.plain)
        .overlay {
            if outils.reveils.isEmpty {
                if outils.occupe { ProgressView() } else if outils.reveilsLus { ContentUnavailableView("Aucun réveil", systemImage: "alarm") }
            }
        }
        .navigationTitle("Réveils")
        .toolbar {
            Button("Ajouter", systemImage: "plus") { if let place = outils.placeLibre { edite = Reveil(id: place) } }
                .disabled(!outils.reveilsLus || outils.placeLibre == nil || outils.occupe)
        }
        .tint(.orange)
        .onAppear { if !outils.reveilsLus { outils.faire { try await outils.lireReveils() } } }
        .sheet(item: $edite) { FicheReveil(outils: outils, reveil: $0) }
    }
}

private struct FicheReveil: View {
    let outils: OutilsFeature
    @State var reveil: Reveil
    @Environment(\.dismiss) private var fermer

    private var horaire: Binding<Date> {
        Binding(get: { Calendar.current.date(bySettingHour: reveil.heure, minute: reveil.minute, second: 0, of: Date()) ?? Date() },
                set: {
                    let c = Calendar.current.dateComponents([.hour, .minute], from: $0)
                    reveil.heure = c.hour ?? 7
                    reveil.minute = c.minute ?? 0
                })
    }

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Heure", selection: horaire, displayedComponents: .hourAndMinute).datePickerStyle(.wheel).labelsHidden().frame(maxWidth: .infinity)
                Section {
                    NavigationLink {
                        List {
                            ForEach(Array(["Lundi", "Mardi", "Mercredi", "Jeudi", "Vendredi", "Samedi", "Dimanche"].enumerated()), id: \.offset) { i, jour in
                                Button { reveil.jours ^= 1 << i } label: {
                                    HStack {
                                        Text("Le " + jour.lowercased()).foregroundStyle(.primary)
                                        Spacer()
                                        if reveil.jours & (1 << i) != 0 { Image(systemName: "checkmark").fontWeight(.semibold) }
                                    }
                                }
                                .accessibilityAddTraits(reveil.jours & (1 << i) != 0 ? .isSelected : [])
                            }
                        }
                        .navigationTitle("Récurrence").navigationBarTitleDisplayMode(.inline)
                    } label: {
                        LabeledContent("Récurrence", value: reveil.repetition)
                    }
                    LabeledContent("Nom") { TextField("Réveil", text: $reveil.nom).multilineTextAlignment(.trailing) }
                }
                if outils.reveils.contains(where: { $0.id == reveil.id }) {
                    Button("Supprimer le réveil", role: .destructive) {
                        let r = reveil
                        outils.faire { try await outils.supprimer(r) }
                        fermer()
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .navigationTitle("Réveil").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { fermer() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") {
                        var r = reveil
                        r.actif = true
                        r.nom = String(r.nom.trimmingCharacters(in: .whitespacesAndNewlines).prefix(20))
                        if r.nom.isEmpty { r.nom = "Réveil" }
                        let final = r
                        outils.faire { try await outils.enregistrer(final) }
                        fermer()
                    }
                }
            }
        }
        .tint(.orange)
    }
}

/// Comme l'appli Meteo : un ciel qui suit le temps qu'il fait, et des cartes translucides.
private struct PageMeteo: View {
    @ObservedObject var outils: OutilsFeature
    @State private var ville = ""
    @State private var recherche = false

    private var ciel: [Color] {
        let code = outils.meteo?.current.weather_code ?? 0
        let h = Calendar.current.component(.hour, from: Date())
        if h < 7 || h >= 20 { return [Color(red: 0.04, green: 0.06, blue: 0.18), Color(red: 0.16, green: 0.20, blue: 0.40)] }
        if code <= 2 { return [Color(red: 0.16, green: 0.44, blue: 0.80), Color(red: 0.42, green: 0.68, blue: 0.92)] }
        return [Color(red: 0.27, green: 0.35, blue: 0.46), Color(red: 0.47, green: 0.55, blue: 0.64)]
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if let m = outils.meteo {
                    let temps = Meteo.description(m.current.weather_code)
                    VStack(spacing: 0) {
                        Text(outils.ville?.nom ?? "").font(.title)
                        Text("\(degres(m.current.temperature_2m))°").font(.system(size: 92, weight: .thin))
                        Text(temps.texte).font(.title3.weight(.medium)).foregroundStyle(.secondary)
                        Text("↑\(degres(m.daily.temperature_2m_max.first ?? nil))°  ↓\(degres(m.daily.temperature_2m_min.first ?? nil))°").font(.title3.weight(.medium))
                    }
                    .padding(.vertical, 18)
                    heures(m)
                    jours(m)
                    Text((outils.meteoEnvoyee.map { "Envoyée à la montre à \($0.formatted(date: .omitted, time: .shortened)). " } ?? "")
                         + "Données Open-Meteo, qui reçoit seulement la ville choisie.")
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                } else {
                    ContentUnavailableView(outils.ville == nil ? "Choisis ta ville" : "En attente…", systemImage: "cloud.sun.fill",
                                           description: Text("Touche la loupe. Open-Meteo reçoit seulement la ville, jamais ta position."))
                }
                if let texte = outils.message { Label(texte, systemImage: "exclamationmark.triangle.fill").font(.subheadline) }
            }
            .padding(.horizontal, 16).padding(.bottom, 32).frame(maxWidth: .infinity)
        }
        .background { LinearGradient(colors: ciel, startPoint: .top, endPoint: .bottom).ignoresSafeArea() }
        .environment(\.colorScheme, .dark)
        .navigationBarTitleDisplayMode(.inline).toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar {
            Button("Envoyer à la montre", systemImage: "arrow.clockwise") { outils.faire { try await outils.envoyerMeteo() } }.disabled(outils.occupe || outils.ville == nil)
            Button("Choisir la ville", systemImage: "magnifyingglass") { recherche = true }.disabled(outils.occupe)
        }
        .alert("Ta ville", isPresented: $recherche) {
            TextField("Ville", text: $ville)
            Button("Annuler", role: .cancel) {}
            Button("Choisir") {
                let nom = ville.trimmingCharacters(in: .whitespacesAndNewlines)
                if !nom.isEmpty { outils.faire { try await outils.choisirVille(nom) } }
                ville = ""
            }
        }
    }

    private func degres(_ t: Double?) -> Int { Int((t ?? 0).rounded()) }

    private func panneau<C: View>(_ titre: String, _ icone: String, @ViewBuilder _ contenu: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(titre, systemImage: icone).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Divider()
            contenu()
        }
        .padding(14).background(.ultraThinMaterial, in: .rect(cornerRadius: 20, style: .continuous))
    }

    private func heures(_ m: Meteo) -> some View {
        let maintenant = Int(Date().timeIntervalSince1970)
        let suite = Array(m.hourly.time.indices.filter { m.hourly.time[$0] > maintenant - 3600 }.prefix(24))
        return panneau("PRÉVISIONS PAR HEURE", "clock") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 22) {
                    ForEach(suite, id: \.self) { i in
                        VStack(spacing: 10) {
                            Text(i == suite.first ? "Mnt" : "\(Calendar.current.component(.hour, from: Date(timeIntervalSince1970: TimeInterval(m.hourly.time[i])))) h").font(.subheadline.weight(.semibold))
                            Image(systemName: Meteo.description(m.hourly.weather_code[i] ?? -1).icone).symbolRenderingMode(.multicolor).frame(height: 24)
                            Text("\(degres(m.hourly.temperature_2m[i]))°").font(.title3.weight(.medium))
                        }
                    }
                }
            }
        }
    }

    private func jours(_ m: Meteo) -> some View {
        let suite = Array(m.daily.time.indices.prefix(7))
        let bas = suite.compactMap { m.daily.temperature_2m_min[$0] }.min() ?? 0
        let ecart = max(1, (suite.compactMap { m.daily.temperature_2m_max[$0] }.max() ?? 1) - bas)
        return panneau("PRÉVISIONS SUR 7 JOURS", "calendar") {
            ForEach(suite, id: \.self) { i in
                let mini = m.daily.temperature_2m_min[i] ?? 0, maxi = m.daily.temperature_2m_max[i] ?? 0
                HStack(spacing: 10) {
                    Text(i == 0 ? "Auj." : jour(m.daily.time[i])).font(.title3.weight(.medium)).frame(width: 52, alignment: .leading)
                    Image(systemName: Meteo.description(m.daily.weather_code[i] ?? -1).icone).symbolRenderingMode(.multicolor).frame(width: 32)
                    Text("\(degres(mini))°").foregroundStyle(.secondary).frame(width: 38, alignment: .trailing)
                    GeometryReader { zone in
                        Capsule().fill(.black.opacity(0.2))
                        Capsule().fill(LinearGradient(colors: [.cyan, .green, .yellow], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(6, zone.size.width * (maxi - mini) / ecart)).offset(x: zone.size.width * (mini - bas) / ecart)
                    }
                    .frame(height: 5)
                    Text("\(degres(maxi))°").frame(width: 38, alignment: .trailing)
                }
                .font(.title3.weight(.medium)).monospacedDigit()
                if i != suite.last { Divider() }
            }
        }
    }

    private func jour(_ t: Int) -> String {
        Date(timeIntervalSince1970: TimeInterval(t + 43_200)).formatted(.dateTime.weekday(.abbreviated).locale(Locale(identifier: "fr_FR"))).capitalized
    }
}

// MARK: - Reglages

private struct Reglages: View {
    @ObservedObject var link: WatchLink
    @ObservedObject var outils: OutilsFeature
    @Binding var avance: Bool
    @State private var copie = false
    @State private var compte = ""
    @State private var erreur = false

    var body: some View {
        List {
            Section {
                LabeledContent("État") {
                    Text(outils.compteRefuse ? "Refusé par la montre" : link.compteEnvoye ? "Enregistré" : "À remettre")
                        .foregroundStyle(link.compteEnvoye && !outils.compteRefuse ? .green : .orange)
                }
                SecureField(link.compteEnvoye ? "Changer l’ID de compte" : "ID de compte Huawei", text: $compte).keyboardType(.numberPad)
                Button("Enregistrer et reconnecter") {
                    if link.enregistrerCompte(compte) { compte = ""; erreur = false } else { erreur = true }
                }
                .disabled(compte.isEmpty && !link.compteConnu)
            } header: {
                Text("Compte Huawei")
            } footer: {
                Text(erreur ? "Ce numéro n’est pas bon : il n’a que des chiffres."
                     : "Le numéro du compte lié à ta montre. Il reste dans le trousseau de cet iPhone et part seulement vers la montre. Avec un mauvais numéro, la montre peut proposer une réinitialisation : ne l’accepte pas.")
            }
            Section("Ma montre") {
                Button { link.refresh() } label: { Ligne(titre: "Actualiser", icone: "arrow.clockwise", couleur: .blue) }.disabled(!link.isPaired || link.busy != nil)
                Button { avance = true } label: { Ligne(titre: "Connexion avancée", icone: "antenna.radiowaves.left.and.right", couleur: .gray) }
                Button {
                    UIPasteboard.general.string = link.logText
                    copie = true
                    Task {
                        try? await Task.sleep(for: .seconds(2))
                        copie = false
                    }
                } label: { Ligne(titre: copie ? "Copié" : "Copier le Journal", icone: copie ? "checkmark" : "doc.on.doc.fill", couleur: .indigo) }
            }
            if !link.watchInfo.isEmpty {
                Section("Informations") {
                    ForEach(link.watchInfo, id: \.self) { Text(link.display($0.text)).font(.subheadline).foregroundStyle(.secondary) }
                }
            }
            if link.connectedName != nil { Section { Button("Déconnecter la montre", role: .destructive) { link.disconnect() }.frame(maxWidth: .infinity) } }
            Section {
                Link("Code source", destination: URL(string: "https://github.com/Deriveur10/platine-iphone")!)
            } footer: {
                Text("Construit sur HuaSideload, avec Gadgetbridge et JoyoFit. Logiciel libre, licence AGPL-3.0.")
            }
        }
        .navigationTitle("Réglages")
    }
}

// MARK: - Captures d'ecran (simulateur seulement)

#if targetEnvironment(simulator)
private struct Apercu: View {
    @ObservedObject var link: WatchLink
    @ObservedObject var outils: OutilsFeature
    let page: String

    var body: some View {
        Group {
            switch page {
            case "sante": Onglets(link: link, outils: outils, onglet: 1)
            case "fonctions": Onglets(link: link, outils: outils, onglet: 2)
            case "reglages": Onglets(link: link, outils: outils, onglet: 3)
            case "sommeil": NavigationStack { PageSommeil(outils: outils) }
            case "reveils": NavigationStack { PageReveils(outils: outils) }
            case "meteo": NavigationStack { PageMeteo(outils: outils) }
            case "seances": NavigationStack { PageSport(outils: outils) }
            default: Onglets(link: link, outils: outils)
            }
        }
        .onAppear {
            outils.exemples()
            link.exemples()
        }
    }
}
#endif
