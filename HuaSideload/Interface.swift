import Charts
import SwiftUI
import UIKit

// Interface de « Mes trucs » : verre et lueurs, par-dessus HuaSideload (AGPL-3.0).
// L'ecran d'origine reste accessible en entier dans Reglages > Connexion avancee.

// MARK: - Style

extension View {
    /// Verre liquide sur iOS 26, verre depoli avant.
    @ViewBuilder func verre(_ rayon: CGFloat = 28, teinte: Color? = nil) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            if let teinte {
                self.glassEffect(.regular.tint(teinte.opacity(0.22)), in: .rect(cornerRadius: rayon))
            } else {
                self.glassEffect(.regular, in: .rect(cornerRadius: rayon))
            }
        } else {
            verreDepoli(rayon, teinte: teinte)
        }
        #else
        verreDepoli(rayon, teinte: teinte)
        #endif
    }

    func verreDepoli(_ rayon: CGFloat, teinte: Color?) -> some View {
        let forme = RoundedRectangle(cornerRadius: rayon, style: .continuous)
        return background((teinte ?? .white).opacity(teinte == nil ? 0.04 : 0.16), in: forme)
            .background(.ultraThinMaterial, in: forme)
            .overlay(forme.strokeBorder(LinearGradient(colors: [.white.opacity(0.35), .white.opacity(0.05)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
    }

    func lueur(_ couleur: Color, _ force: CGFloat = 14) -> some View { shadow(color: couleur.opacity(0.65), radius: force) }

    /// Les listes de HuaSideload, posees sur le fond lumineux.
    func listeDeVerre(_ couleur: Color) -> some View {
        scrollContentBackground(.hidden).background { Fond(couleur: couleur) }
    }
}

struct Fond: View {
    var couleur: Color

    var body: some View {
        ZStack {
            Color(red: 0.03, green: 0.03, blue: 0.07)
            RadialGradient(colors: [couleur.opacity(0.50), .clear], center: .init(x: 0.1, y: 0.0), startRadius: 0, endRadius: 420)
            RadialGradient(colors: [Color.indigo.opacity(0.45), .clear], center: .init(x: 1.0, y: 0.35), startRadius: 0, endRadius: 380)
            RadialGradient(colors: [couleur.opacity(0.22), .clear], center: .init(x: 0.2, y: 1.0), startRadius: 0, endRadius: 420)
        }
        .ignoresSafeArea()
    }
}

private struct Carte<Contenu: View>: View {
    var teinte: Color?
    @ViewBuilder var contenu: Contenu

    var body: some View {
        VStack(alignment: .leading, spacing: 8) { contenu }.frame(maxWidth: .infinity, alignment: .leading).padding(18).verre(teinte: teinte)
    }
}

private struct Entete: View {
    let titre: String
    let icone: String
    let couleur: Color

    var body: some View {
        Label { Text(titre).foregroundStyle(.white.opacity(0.85)) } icon: { Image(systemName: icone).foregroundStyle(couleur).lueur(couleur, 8) }
            .font(.subheadline.weight(.semibold))
    }
}

private struct Bouton: View {
    let titre: String
    let icone: String
    var couleur: Color = .cyan
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(titre, systemImage: icone).font(.headline).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 54)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .verre(27, teinte: couleur)
    }
}

/// Une page qui defile sur le fond lumineux.
private struct Page<Contenu: View>: View {
    let titre: String
    let couleur: Color
    @ViewBuilder var contenu: Contenu

    var body: some View {
        ScrollView {
            VStack(spacing: 14) { contenu }.padding(.horizontal, 16).padding(.bottom, 32)
        }
        .background { Fond(couleur: couleur) }
        .navigationTitle(titre)
    }
}

private struct Info: View {
    let texte: String?

    var body: some View {
        if let texte {
            Label(texte, systemImage: "exclamationmark.circle.fill").font(.subheadline).foregroundStyle(.orange)
                .frame(maxWidth: .infinity, alignment: .leading).padding(16).verre(22, teinte: .orange)
        }
    }
}

// MARK: - Racine

struct MonAppli: View {
    @StateObject private var link = WatchLink()

    var body: some View {
        Group {
            if let outils = link.features.lazy.compactMap({ $0 as? OutilsFeature }).first {
                Onglets(link: link, outils: outils)
            } else {
                ContentView(link: link)
            }
        }
        .preferredColorScheme(.dark)
        .environment(\.locale, Locale(identifier: "fr_FR"))
    }
}

private struct Onglets: View {
    @ObservedObject var link: WatchLink
    @ObservedObject var outils: OutilsFeature
    @State private var avance = false

    var body: some View {
        TabView {
            NavigationStack { Resume(link: link, outils: outils, avance: $avance) }
                .tabItem { Label("Résumé", systemImage: "circle.hexagongrid.fill") }
            NavigationStack { Sante(link: link, outils: outils) }
                .tabItem { Label("Santé", systemImage: "heart.fill") }
            NavigationStack { Fonctions(link: link, outils: outils) }
                .tabItem { Label("Fonctions", systemImage: "square.grid.2x2.fill") }
            NavigationStack { Reglages(link: link, avance: $avance) }
                .tabItem { Label("Réglages", systemImage: "gearshape.fill") }
        }
        .tint(.cyan)
        .onChange(of: link.isPaired, initial: true) { _, relie in if relie { link.loadHealth() } }
        .sheet(isPresented: $avance) {
            ContentView(link: link).preferredColorScheme(.dark)
        }
        .overlay {
            if outils.telephoneSonne {
                VStack(spacing: 24) {
                    Image(systemName: "iphone.radiowaves.left.and.right").font(.system(size: 72)).foregroundStyle(.cyan).lueur(.cyan, 30)
                    Text("Ta montre cherche cet iPhone").font(.title2.bold()).multilineTextAlignment(.center)
                    Bouton(titre: "Trouvé !", icone: "checkmark") { outils.arreterSonnerie(prevenir: true) }
                }
                .padding(28).frame(maxWidth: .infinity, maxHeight: .infinity).background { Fond(couleur: .cyan) }
            }
        }
    }
}

// MARK: - Resume

private struct Resume: View {
    @ObservedObject var link: WatchLink
    @ObservedObject var outils: OutilsFeature
    @Binding var avance: Bool

    private var coeur: Int? { link.healthSamples.last { ($0.heartRate ?? 0) > 0 && ($0.heartRate ?? 255) < 250 }?.heartRate }
    private var oxygene: Int? { link.healthSamples.last { (70...100).contains($0.spo2 ?? 0) }?.spo2 }

    var body: some View {
        Page(titre: "Résumé", couleur: .cyan) {
            montre
            if link.isPaired {
                activite
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible())], spacing: 14) {
                    mesure("Cœur", "heart.fill", .pink, coeur.map(String.init), "bpm")
                    mesure("Oxygène", "lungs.fill", .mint, oxygene.map(String.init), "%")
                }
                NavigationLink { PageMeteo(outils: outils) } label: { carteMeteo }.buttonStyle(.plain)
                Bouton(titre: outils.montreSonne ? "Arrêter la sonnerie" : "Trouver ma montre", icone: "applewatch.radiowaves.left.and.right") {
                    outils.faire { try await outils.trouverMontre() }
                }
                Info(texte: outils.message)
            } else {
                Connexion(link: link, avance: $avance)
            }
        }
        .refreshable { link.loadHealth() }
    }

    private var montre: some View {
        Carte(teinte: .cyan) {
            HStack(spacing: 16) {
                Image(systemName: "applewatch").font(.system(size: 46)).foregroundStyle(.white).lueur(.cyan, 18)
                VStack(alignment: .leading, spacing: 4) {
                    Text(link.connectedName ?? "Ma montre").font(.title3.bold()).lineLimit(1).minimumScaleFactor(0.7)
                    HStack(spacing: 6) {
                        Circle().fill(link.isPaired ? .green : .orange).frame(width: 8, height: 8).lueur(link.isPaired ? .green : .orange, 6)
                        Text(link.isPaired ? "Connectée" : link.isConnecting ? "Connexion…" : "Non connectée").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if let pile = link.battery {
                    ZStack {
                        Anneau(part: Double(pile) / 100, couleur: pile > 20 ? .green : .red, trait: 6)
                        Text("\(pile)").font(.headline.monospacedDigit())
                    }
                    .frame(width: 56, height: 56)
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
            Entete(titre: "Activité du jour", icone: "figure.run", couleur: .green)
            HStack(spacing: 22) {
                ZStack {
                    Anneau(part: Double(t?.steps ?? 0) / 10_000, couleur: .green, trait: 13)
                    Anneau(part: Double(calories) / 500, couleur: .orange, trait: 13).padding(17)
                    Anneau(part: km / 7, couleur: .cyan, trait: 13).padding(34)
                }
                .frame(width: 128, height: 128).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 10) {
                    ligne("\(t?.steps ?? 0)", "pas", .green)
                    ligne("\(calories)", "kcal", .orange)
                    ligne(km.formatted(.number.precision(.fractionLength(1))), "km", .cyan)
                }
            }
            .padding(.top, 8)
            if link.healthLoading { ProgressView().padding(.top, 6) }
        }
    }

    private func ligne(_ valeur: String, _ unite: String, _ couleur: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(valeur).font(.system(.title2, design: .rounded, weight: .bold)).monospacedDigit().foregroundStyle(couleur)
            Text(unite).font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private func mesure(_ titre: String, _ icone: String, _ couleur: Color, _ valeur: String?, _ unite: String) -> some View {
        Carte(teinte: couleur) {
            Entete(titre: titre, icone: icone, couleur: couleur)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(valeur ?? "–").font(.system(size: 36, weight: .bold, design: .rounded)).monospacedDigit()
                Text(unite).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var carteMeteo: some View {
        Carte(teinte: .blue) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Entete(titre: outils.ville?.nom ?? "Météo", icone: "location.fill", couleur: .cyan)
                    if let m = outils.meteo {
                        Text("\(Int(m.current.temperature_2m.rounded()))°").font(.system(size: 40, weight: .light, design: .rounded))
                        Text(Meteo.description(m.current.weather_code).texte).foregroundStyle(.secondary)
                    } else {
                        Text(outils.ville == nil ? "Choisis ta ville" : "En attente…").foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: outils.meteo.map { Meteo.description($0.current.weather_code).icone } ?? "cloud.sun.fill")
                    .symbolRenderingMode(.multicolor).font(.system(size: 46)).lueur(.cyan, 16)
            }
        }
    }
}

private struct Anneau: View {
    let part: Double
    let couleur: Color
    let trait: CGFloat

    var body: some View {
        ZStack {
            Circle().stroke(couleur.opacity(0.18), lineWidth: trait)
            Circle().trim(from: 0, to: min(max(part, 0.001), 1))
                .stroke(couleur.gradient, style: StrokeStyle(lineWidth: trait, lineCap: .round))
                .rotationEffect(.degrees(-90)).lueur(couleur, 6)
        }
        .padding(trait / 2)
        .animation(.smooth, value: part)
    }
}

private struct Connexion: View {
    @ObservedObject var link: WatchLink
    @Binding var avance: Bool

    var body: some View {
        if link.connectedName != nil, link.hasSavedPairing {
            Bouton(titre: "Se relier à la montre", icone: "link") { link.pair() }.disabled(!link.huaweiChannelReady || link.busy != nil)
        } else if link.connectedName == nil {
            Bouton(titre: link.isScanning ? "Recherche…" : "Chercher ma montre", icone: "magnifyingglass") { link.startScan() }.disabled(link.isScanning)
            ForEach(link.devices.filter(\.looksHuawei)) { appareil in
                Bouton(titre: appareil.name, icone: "applewatch", couleur: .indigo) { link.connect(appareil) }
            }
        }
        Bouton(titre: "Connexion avancée", icone: "slider.horizontal.3", couleur: .gray) { avance = true }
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
        Page(titre: "Santé", couleur: .pink) {
            if !link.isPaired { Info(texte: "Connecte d’abord ta montre dans Résumé.") }
            direct
            courbe("Cœur · 24 h", "heart.fill", .pink, coeur, "bpm")
            courbe("Oxygène · 24 h", "lungs.fill", .mint, oxygene, "%")
            NavigationLink { PageSport(outils: outils) } label: { lien("Séances de sport", "figure.run", .green) }.buttonStyle(.plain)
            NavigationLink { PageCapteurs(outils: outils) } label: { lien("Capteurs et alertes", "sensor.fill", .purple) }.buttonStyle(.plain)
            if let erreur = link.healthError { Info(texte: erreur) }
        }
        .refreshable { link.loadHealth() }
    }

    private var direct: some View {
        Carte(teinte: .pink) {
            HStack(spacing: 16) {
                Image(systemName: "heart.fill").font(.system(size: 48)).foregroundStyle(.pink).lueur(.pink, 22)
                    .symbolEffect(.bounce, value: link.heartBeatCount)
                VStack(alignment: .leading, spacing: 0) {
                    Text(link.heartRate.map(String.init) ?? "–").font(.system(size: 50, weight: .bold, design: .rounded)).monospacedDigit()
                        .contentTransition(.numericText()).animation(.default, value: link.heartRate)
                    Text(link.heartStreaming ? "bpm, en direct" : "Cœur en direct").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Button { link.setHeartStreaming(!link.heartStreaming) } label: {
                    Image(systemName: link.heartStreaming ? "stop.fill" : "play.fill").font(.title2).foregroundStyle(.white).frame(width: 58, height: 58)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain).verre(29, teinte: .pink).disabled(!link.isPaired)
                .accessibilityLabel(link.heartStreaming ? "Arrêter" : "Mesurer")
            }
        }
    }

    @ViewBuilder private func courbe(_ titre: String, _ icone: String, _ couleur: Color, _ liste: [Point], _ unite: String) -> some View {
        Carte {
            Entete(titre: titre, icone: icone, couleur: couleur)
            if let dernier = liste.last, let mini = liste.map(\.valeur).min(), let maxi = liste.map(\.valeur).max() {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text("\(dernier.valeur)").font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit()
                    Text(unite).foregroundStyle(.secondary)
                    Spacer()
                    Text("\(mini) à \(maxi)").font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                }
                Chart(liste) { point in
                    LineMark(x: .value("Heure", point.heure), y: .value(unite, point.valeur), series: .value("Suite", point.suite))
                        .foregroundStyle(couleur).interpolationMethod(.monotone)
                    if unite == "%" { PointMark(x: .value("Heure", point.heure), y: .value(unite, point.valeur)).foregroundStyle(couleur).symbolSize(18) }
                }
                .chartYScale(domain: max(0, mini - 5)...(unite == "%" ? 100 : maxi + 5))
                .frame(height: 130).lueur(couleur, 8)
            } else {
                Text(link.healthLoading ? "Lecture de la montre…" : "Pas encore de mesure").foregroundStyle(.secondary).padding(.top, 4)
            }
        }
    }

    private func lien(_ titre: String, _ icone: String, _ couleur: Color) -> some View {
        Carte {
            HStack {
                Entete(titre: titre, icone: icone, couleur: couleur)
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
        }
    }
}

private struct PageSport: View {
    @ObservedObject var outils: OutilsFeature

    var body: some View {
        Page(titre: "Sport", couleur: .green) {
            Info(texte: outils.message)
            if outils.seances.isEmpty {
                if outils.occupe { ProgressView().padding(40) } else {
                    Text(outils.seancesLues ? "Aucune séance ces 30 derniers jours" : "Séances pas encore lues").foregroundStyle(.secondary).padding(40)
                }
            }
            ForEach(outils.seances) { s in
                Carte {
                    HStack(spacing: 14) {
                        Image(systemName: s.icone).font(.title).foregroundStyle(.green).lueur(.green, 12).frame(width: 44)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(s.nom).font(.headline)
                            Text(s.debut.formatted(.dateTime.weekday(.wide).day().month().hour().minute())).font(.subheadline).foregroundStyle(.secondary)
                            Text(detail(s)).font(.subheadline.monospacedDigit())
                        }
                    }
                }
            }
        }
        .onAppear { if !outils.seancesLues { lire() } }
        .toolbar { Button("Actualiser", systemImage: "arrow.clockwise", action: lire).disabled(outils.occupe) }
    }

    private func lire() { outils.faire { try await outils.lireSeances() } }

    private func detail(_ s: Seance) -> String {
        var parts = ["\(s.minutes) min"]
        if let d = s.distance, d > 0 { parts.append((Double(d) / 1000).formatted(.number.precision(.fractionLength(2))) + " km") }
        if let c = s.calories, c > 0 { parts.append("\(c) kcal") }
        return parts.joined(separator: " · ")
    }
}

private struct PageCapteurs: View {
    @ObservedObject var outils: OutilsFeature

    var body: some View {
        Page(titre: "Capteurs", couleur: .purple) {
            Info(texte: outils.message)
            ForEach(Capteur.allCases) { capteur in
                Carte {
                    Toggle(isOn: Binding(get: { outils.etat(capteur) ?? false },
                                         set: { actif in outils.faire { try await outils.regler(capteur, actif) } })) {
                        VStack(alignment: .leading, spacing: 3) {
                            Entete(titre: capteur.titre, icone: capteur.icone, couleur: .purple)
                            if outils.etat(capteur) == nil { Text("Jamais réglé depuis cette appli").font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                    .tint(.purple).disabled(outils.occupe)
                }
            }
            Carte {
                HStack {
                    Entete(titre: "Alerte cœur rapide", icone: "bell.badge.fill", couleur: .pink)
                    Spacer()
                    Picker("Alerte", selection: Binding(get: { outils.alerteCoeur }, set: { bpm in outils.faire { try await outils.reglerAlerte(bpm) } })) {
                        Text("Non").tag(0)
                        ForEach(Array(stride(from: 100, through: 150, by: 10)), id: \.self) { Text("\($0) bpm").tag($0) }
                    }
                    .disabled(outils.occupe)
                }
            }
            Text("La montre ne dit pas ses réglages actuels : tu vois ici ce que cette appli lui a envoyé. Ce n’est pas un appareil médical.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Fonctions

private struct Fonctions: View {
    @ObservedObject var link: WatchLink
    @ObservedObject var outils: OutilsFeature

    var body: some View {
        Page(titre: "Fonctions", couleur: .indigo) {
            if !link.isPaired { Info(texte: "Connecte d’abord ta montre dans Résumé.") }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible())], spacing: 14) {
                tuile("Réveils", "alarm.fill", .orange) { PageReveils(outils: outils) }
                tuile("Météo", "cloud.sun.fill", .cyan) { PageMeteo(outils: outils) }
                tuile("Applis et cadrans", "square.and.arrow.down.fill", .blue) {
                    liste("Applis et cadrans", .blue) { InstallTab(link: link, filmMode: false, hiddenApps: []) }
                }
                tuile("Musique", "music.note", .pink) { liste("Musique", .pink) { MusicSection(link: link) } }
                tuile("Message", "paperplane.fill", .green) { liste("Message", .green) { NotificationSection(link: link) } }
                tuile("Haut-parleur", "speaker.wave.3.fill", .purple) { liste("Haut-parleur", .purple) { WatchSpeakerSection(speaker: link.speaker) } }
                tuile("Sport", "figure.run", .green) { PageSport(outils: outils) }
                tuile("Capteurs", "sensor.fill", .purple) { PageCapteurs(outils: outils) }
            }
            .disabled(!link.isPaired).opacity(link.isPaired ? 1 : 0.5)
        }
    }

    private func liste<C: View>(_ titre: String, _ couleur: Color, @ViewBuilder _ contenu: () -> C) -> some View {
        List { contenu().listRowBackground(Rectangle().fill(.ultraThinMaterial)) }
            .listeDeVerre(couleur).navigationTitle(titre).navigationBarTitleDisplayMode(.inline)
    }

    private func tuile<D: View>(_ titre: String, _ icone: String, _ couleur: Color, @ViewBuilder _ page: @escaping () -> D) -> some View {
        NavigationLink(destination: page) {
            VStack(alignment: .leading) {
                Image(systemName: icone).font(.system(size: 32)).foregroundStyle(couleur).lueur(couleur, 16)
                Spacer()
                Text(titre).font(.headline).multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, minHeight: 96, alignment: .leading).padding(18).contentShape(.rect).verre(teinte: couleur)
        }
        .buttonStyle(.plain)
    }
}

private struct PageReveils: View {
    @ObservedObject var outils: OutilsFeature
    @State private var edite: Reveil?

    var body: some View {
        Page(titre: "Réveils", couleur: .orange) {
            Info(texte: outils.message)
            if outils.reveils.isEmpty {
                if outils.occupe { ProgressView().padding(40) } else if outils.reveilsLus {
                    Text("Aucun réveil sur la montre").foregroundStyle(.secondary).padding(40)
                }
            }
            ForEach(outils.reveils) { r in
                Carte(teinte: r.actif ? .orange : nil) {
                    HStack {
                        Button { edite = r } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.horaire).font(.system(size: 46, weight: .light, design: .rounded)).monospacedDigit()
                                Text("\(r.nom), \(r.repetition)").font(.subheadline).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        Toggle("Actif", isOn: Binding(get: { r.actif }, set: { actif in
                            var change = r
                            change.actif = actif
                            outils.faire { try await outils.enregistrer(change) }
                        }))
                        .labelsHidden().tint(.orange).disabled(outils.occupe)
                    }
                }
            }
            if outils.reveilsLus, let place = outils.placeLibre {
                Bouton(titre: "Ajouter un réveil", icone: "plus", couleur: .orange) { edite = Reveil(id: place) }.disabled(outils.occupe)
            }
        }
        .onAppear { outils.faire { try await outils.lireReveils() } }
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
            Page(titre: "Réveil", couleur: .orange) {
                DatePicker("Heure", selection: horaire, displayedComponents: .hourAndMinute).datePickerStyle(.wheel).labelsHidden()
                    .frame(maxWidth: .infinity).verre()
                HStack(spacing: 6) {
                    ForEach(Array(["L", "M", "M", "J", "V", "S", "D"].enumerated()), id: \.offset) { i, jour in
                        let choisi = reveil.jours & (1 << i) != 0
                        Button { reveil.jours ^= 1 << i } label: {
                            Text(jour).font(.headline).foregroundStyle(choisi ? .white : .secondary).frame(maxWidth: .infinity, minHeight: 46).contentShape(.rect)
                        }
                        .buttonStyle(.plain).verre(23, teinte: choisi ? .orange : nil)
                        .accessibilityLabel(["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"][i])
                        .accessibilityAddTraits(choisi ? .isSelected : [])
                    }
                }
                TextField("Nom", text: $reveil.nom).padding(18).verre()
                Bouton(titre: "Supprimer", icone: "trash.fill", couleur: .red) {
                    let r = reveil
                    outils.faire { try await outils.supprimer(r) }
                    fermer()
                }
            }
            .navigationBarTitleDisplayMode(.inline)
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
        .preferredColorScheme(.dark)
    }
}

private struct PageMeteo: View {
    @ObservedObject var outils: OutilsFeature
    @State private var ville = ""

    var body: some View {
        Page(titre: "Météo", couleur: .blue) {
            if let m = outils.meteo {
                let ciel = Meteo.description(m.current.weather_code)
                VStack(spacing: 2) {
                    Image(systemName: ciel.icone).symbolRenderingMode(.multicolor).font(.system(size: 64)).lueur(.cyan, 24)
                    Text("\(Int(m.current.temperature_2m.rounded()))°").font(.system(size: 84, weight: .thin, design: .rounded))
                    Text(outils.ville?.nom ?? "").font(.title3.bold())
                    Text(ciel.texte).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 22).verre(teinte: .blue)
                Carte {
                    ForEach(Array(m.daily.time.indices.prefix(7)), id: \.self) { i in
                        HStack {
                            Text(i == 0 ? "Aujourd’hui" : Date(timeIntervalSince1970: TimeInterval(m.daily.time[i] + 43_200)).formatted(.dateTime.weekday(.wide).locale(Locale(identifier: "fr_FR"))).capitalized)
                            Spacer()
                            Image(systemName: Meteo.description(m.daily.weather_code[i] ?? -1).icone).symbolRenderingMode(.multicolor).frame(width: 34)
                            Text("\(Int((m.daily.temperature_2m_min[i] ?? 0).rounded()))°").foregroundStyle(.secondary).frame(width: 40, alignment: .trailing)
                            Text("\(Int((m.daily.temperature_2m_max[i] ?? 0).rounded()))°").bold().frame(width: 40, alignment: .trailing)
                        }
                        .monospacedDigit().padding(.vertical, 5)
                    }
                }
            }
            TextField(outils.ville == nil ? "Ta ville" : "Changer de ville", text: $ville).submitLabel(.search).autocorrectionDisabled()
                .padding(18).verre().onSubmit(chercher)
            Bouton(titre: outils.occupe ? "Envoi…" : ville.isEmpty ? "Envoyer à la montre" : "Choisir cette ville", icone: "paperplane.fill", couleur: .blue, action: chercher)
                .disabled(outils.occupe || (ville.isEmpty && outils.ville == nil))
            Info(texte: outils.message)
            Text(outils.meteoEnvoyee.map { "Envoyée à la montre à \($0.formatted(date: .omitted, time: .shortened)). " } ?? "")
                .font(.footnote).foregroundStyle(.secondary)
            Text("Données Open-Meteo. Seule la ville choisie leur est envoyée, jamais ta position.").font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func chercher() {
        let nom = ville.trimmingCharacters(in: .whitespacesAndNewlines)
        outils.faire {
            if nom.isEmpty { try await outils.envoyerMeteo() } else { try await outils.choisirVille(nom) }
            ville = ""
        }
    }
}

// MARK: - Reglages

private struct Reglages: View {
    @ObservedObject var link: WatchLink
    @Binding var avance: Bool
    @State private var copie = false

    var body: some View {
        Page(titre: "Réglages", couleur: .gray) {
            Bouton(titre: "Connexion avancée", icone: "slider.horizontal.3") { avance = true }
            Bouton(titre: "Actualiser la montre", icone: "arrow.clockwise") { link.refresh() }.disabled(!link.isPaired || link.busy != nil)
            Bouton(titre: copie ? "Copié" : "Copier le Journal", icone: copie ? "checkmark" : "doc.on.doc.fill") {
                UIPasteboard.general.string = link.logText
                copie = true
                Task {
                    try? await Task.sleep(for: .seconds(2))
                    copie = false
                }
            }
            if !link.watchInfo.isEmpty {
                Carte {
                    Entete(titre: "Ma montre", icone: "applewatch", couleur: .cyan)
                    ForEach(link.watchInfo, id: \.self) { Text(link.display($0.text)).font(.subheadline).foregroundStyle(.secondary).padding(.top, 2) }
                }
            }
            if link.connectedName != nil {
                Bouton(titre: "Déconnecter la montre", icone: "xmark", couleur: .red) { link.disconnect() }
            }
            Text("Construit sur HuaSideload, avec Gadgetbridge et JoyoFit. Logiciel libre, licence AGPL-3.0.").font(.footnote).foregroundStyle(.secondary)
            Link("Code source", destination: URL(string: "https://github.com/Deriveur10/platine-iphone")!).font(.footnote)
        }
    }
}
