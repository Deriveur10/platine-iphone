import EventKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// Ecran de l'appli iPhone, par-dessus HuaSideload (AGPL-3.0) : les rappels envoyes a la montre, et rien d'autre.
// L'ecran d'origine reste accessible en entier dans Reglages > Connexion avancee.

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
            if let rappels = link.features.lazy.compactMap({ $0 as? RappelsFeature }).first {
                Accueil(link: link, rappels: rappels)
            } else {
                ContentView(link: link)
            }
        }
        .environment(\.locale, Locale(identifier: "fr_FR"))
    }
}

private struct Accueil: View {
    @ObservedObject var link: WatchLink
    @ObservedObject var rappels: RappelsFeature
    @Environment(\.scenePhase) private var phase
    @State private var avance = false
    @State private var chemin: [String] = []

    var body: some View {
        NavigationStack(path: $chemin) {
            List {
                Section {
                    montre
                    if !link.isPaired { Connexion(link: link, avance: $avance) }
                    if link.isPaired, !link.compteEnvoye {
                        Button { chemin = ["reglages"] } label: {
                            Label("Remets ton compte Huawei, sinon la montre refuse tout", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        }
                    }
                } footer: {
                    if let date = rappels.envoyeA {
                        Text("Dernier envoi à la montre : \(date.formatted(.relative(presentation: .named).locale(Locale(identifier: "fr_FR")))). Ouvre Rappels sur la montre pour mettre à jour.")
                    } else {
                        Text("Ouvre Rappels sur la montre, à côté de l’iPhone : elle enregistre la liste et la garde.")
                    }
                }
                Section("À faire") {
                    if rappels.refuse {
                        Text("L’accès aux rappels est coupé.").foregroundStyle(.secondary)
                        Button("Ouvrir les réglages de l’iPhone") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        }
                    } else if rappels.lignes.isEmpty {
                        Text(rappels.lu ? "Tout est fait !" : "Lecture des rappels…").foregroundStyle(.secondary)
                    }
                    ForEach(rappels.lignes) { ligne in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ligne.titre)
                            if !ligne.quand.isEmpty {
                                Text(ligne.quand).font(.subheadline).foregroundStyle(ligne.enRetard ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .navigationTitle("Rappels")
            .toolbar { Button("Réglages", systemImage: "gear") { chemin = ["reglages"] } }
            .navigationDestination(for: String.self) { _ in Reglages(link: link, avance: $avance) }
            .refreshable { await rappels.actualiser() }
        }
        .tint(.orange)
        .sheet(isPresented: $avance) { ContentView(link: link) }
        .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged).receive(on: RunLoop.main)) { _ in lire() }
        .onChange(of: phase, initial: true) { _, etat in if etat == .active { lire() } }
        #if targetEnvironment(simulator)
        .onAppear {
            guard let page = ProcessInfo.processInfo.environment["APERCU"] else { return }
            rappels.exemples(refus: page == "refus")
            if page != "refus" { link.exemples() }
            if page == "reglages" { chemin = ["reglages"] }
        }
        #endif
    }

    private func lire() {
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.environment["APERCU"] != nil { return }
        #endif
        Task { await rappels.actualiser() }
    }

    private var montre: some View {
        HStack(spacing: 14) {
            Image(systemName: "applewatch").font(.system(size: 34, weight: .light)).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text((link.connectedName ?? "Ma montre").replacingOccurrences(of: "HUAWEI ", with: "").capitalized).font(.headline).lineLimit(1)
                Text(link.isPaired ? "Connectée" : link.isConnecting ? "Connexion…" : "Non connectée").font(.subheadline)
                    .foregroundStyle(link.isPaired ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary))
            }
            Spacer()
            if let pile = link.battery { Text("\(pile) %").font(.subheadline).monospacedDigit().foregroundStyle(.secondary) }
        }
        .accessibilityElement(children: .combine)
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

private struct Reglages: View {
    @ObservedObject var link: WatchLink
    @Binding var avance: Bool
    @State private var copie = false
    @State private var choix = false
    @State private var compte = ""
    @State private var erreur = false

    var body: some View {
        List {
            Section {
                Button("Installer l’appli de la montre…") { choix = true }.disabled(!link.isPaired || link.busy != nil)
                if let etat = link.appInstallStatus {
                    StatusCard(state: StatusCard.State(etat.ok), title: etat.text, detail: etat.hint,
                               progress: link.installingPackage != nil ? link.watchAppProgress : nil)
                }
            } footer: {
                Text("Choisis le fichier Rappels .bin dans Fichiers.")
            }
            Section {
                LabeledContent("État") {
                    Text(link.compteEnvoye ? "Enregistré" : "À remettre").foregroundStyle(link.compteEnvoye ? .green : .orange)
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
                     : "Le numéro du compte lié à ta montre. Il reste dans cet iPhone et part seulement vers la montre. Si la montre propose une réinitialisation, refuse : le numéro n’est pas le bon.")
            }
            Section {
                Button("Connexion avancée") { avance = true }
                Button(copie ? "Copié" : "Copier le Journal") {
                    UIPasteboard.general.string = link.logText
                    copie = true
                    Task {
                        try? await Task.sleep(for: .seconds(2))
                        copie = false
                    }
                }
                if link.connectedName != nil { Button("Déconnecter la montre", role: .destructive) { link.disconnect() } }
            }
            Section {
                Link("Code source", destination: URL(string: "https://github.com/Deriveur10/platine-iphone")!)
            } footer: {
                Text("Construit sur HuaSideload, avec Gadgetbridge. Logiciel libre, licence AGPL-3.0.")
            }
        }
        .navigationTitle("Réglages").navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $choix, allowedContentTypes: [.data]) { resultat in
            if case .success(let url) = resultat { link.importWatchApp(url) }
        }
    }
}
