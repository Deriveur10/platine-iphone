import AVFoundation
import Foundation

// Extension de HuaSideload (AGPL-3.0) : reveils, meteo, seances de sport, capteurs sante, trouver la montre et l'iPhone.
// Messages repris de Gadgetbridge et de JoyoFit (AGPL-3.0-or-later, github.com/dzulfikar08/joyofit).
// Aucun serveur Huawei. Seule la meteo passe par Internet : Open-Meteo recoit la ville choisie, rien d'autre.

struct Reveil: Identifiable, Equatable {
    var id: Int // place sur la montre, 1 a 5
    var actif = true
    var heure = 7
    var minute = 0
    var jours = 0 // lundi = 1, mardi = 2, ... dimanche = 64 ; 0 = une seule fois
    var nom = "Réveil"

    var horaire: String { String(format: "%02d:%02d", heure, minute) }
    var repetition: String {
        switch jours {
        case 0: return "Une seule fois"
        case 127: return "Tous les jours"
        case 31: return "En semaine"
        case 96: return "Le week-end"
        default:
            return ["lun.", "mar.", "mer.", "jeu.", "ven.", "sam.", "dim."].enumerated()
                .filter { jours & (1 << $0.offset) != 0 }.map(\.element).joined(separator: " ")
        }
    }
}

struct Seance: Identifiable {
    let id: Int
    let type: Int
    let debut: Date
    let fin: Date
    let calories: Int?
    let distance: Int? // metres
    let pas: Int?

    var minutes: Int { max(0, Int(fin.timeIntervalSince(debut) / 60)) }
    var nom: String { Self.noms[type]?.0 ?? "Séance" }
    var icone: String { Self.noms[type]?.1 ?? "figure.mixed.cardio" }

    private static let noms: [Int: (String, String)] = [
        1: ("Course", "figure.run"), 2: ("Marche", "figure.walk"), 3: ("Vélo", "figure.outdoor.cycle"),
        4: ("Randonnée en montagne", "figure.hiking"), 5: ("Course en salle", "figure.run"), 6: ("Piscine", "figure.pool.swim"),
        7: ("Vélo d’intérieur", "figure.indoor.cycle"), 8: ("Nage en eau libre", "figure.open.water.swim"), 11: ("Trail", "figure.run"),
        13: ("Marche en salle", "figure.walk"), 14: ("Randonnée", "figure.hiking"), 21: ("Corde à sauter", "figure.jumprope"),
        128: ("Ping-pong", "figure.table.tennis"), 129: ("Badminton", "figure.badminton"), 130: ("Tennis", "figure.tennis"),
        131: ("Football", "figure.soccer"), 132: ("Basket", "figure.basketball"), 133: ("Volley", "figure.volleyball"),
        134: ("Elliptique", "figure.elliptical"), 135: ("Rameur", "figure.rower"), 137: ("Yoga", "figure.yoga"),
        138: ("Pilates", "figure.pilates"), 140: ("Musculation", "figure.strengthtraining.traditional"),
        143: ("HIIT", "figure.highintensity.intervaltraining"), 146: ("Entraînement fonctionnel", "figure.strengthtraining.functional"),
        149: ("Boxe", "figure.boxing"), 167: ("Danse", "figure.dance"), 186: ("Rugby", "figure.rugby"),
        210: ("Escalade", "figure.climbing"), 224: ("Padel", "figure.tennis"),
    ]
}

/// Les reglages que la montre accepte mais ne sait pas relire : on retient ce qu'on a envoye.
enum Capteur: String, CaseIterable, Identifiable {
    case coeur, oxygene, sommeil, poignet
    var id: String { rawValue }

    var commande: (service: UInt8, commande: UInt8) {
        switch self {
        case .coeur: return (0x07, 0x17)
        case .oxygene: return (0x07, 0x24)
        case .sommeil: return (0x07, 0x16)
        case .poignet: return (0x01, 0x09)
        }
    }
    var titre: String {
        switch self {
        case .coeur: return "Cœur en continu"
        case .oxygene: return "Oxygène automatique"
        case .sommeil: return "Sommeil détaillé"
        case .poignet: return "Lever le poignet pour allumer"
        }
    }
    var icone: String {
        switch self {
        case .coeur: return "heart.fill"
        case .oxygene: return "lungs.fill"
        case .sommeil: return "bed.double.fill"
        case .poignet: return "hand.raised.fill"
        }
    }
}

struct Ville: Codable, Equatable {
    let nom: String
    let latitude: Double
    let longitude: Double
}

struct Meteo: Decodable {
    struct Actuelle: Decodable {
        let time: Int
        let temperature_2m: Double
        let relative_humidity_2m: Double?
        let apparent_temperature: Double?
        let weather_code: Int
        let wind_speed_10m: Double?
        let wind_direction_10m: Double?
        let uv_index: Double?
    }
    struct Heures: Decodable {
        let time: [Int]
        let temperature_2m: [Double?]
        let weather_code: [Int?]
        let precipitation_probability: [Double?]?
        let uv_index: [Double?]?
    }
    struct Jours: Decodable {
        let time: [Int]
        let weather_code: [Int?]
        let temperature_2m_max: [Double?]
        let temperature_2m_min: [Double?]
        let sunrise: [Int?]
        let sunset: [Int?]
    }
    let current: Actuelle
    let hourly: Heures
    let daily: Jours

    static func description(_ code: Int) -> (texte: String, icone: String, montre: UInt8) {
        switch code {
        case 0, 1: return ("Ensoleillé", "sun.max.fill", 0)
        case 2: return ("Nuageux", "cloud.sun.fill", 1)
        case 3: return ("Couvert", "cloud.fill", 2)
        case 45, 48: return ("Brouillard", "cloud.fog.fill", 18)
        case 51...55, 61: return ("Pluie faible", "cloud.drizzle.fill", 7)
        case 56, 57, 66, 67: return ("Pluie verglaçante", "cloud.sleet.fill", 19)
        case 63: return ("Pluie", "cloud.rain.fill", 8)
        case 65: return ("Forte pluie", "cloud.heavyrain.fill", 9)
        case 71: return ("Neige faible", "cloud.snow.fill", 14)
        case 73, 77, 85, 86: return ("Neige", "cloud.snow.fill", 15)
        case 75: return ("Forte neige", "cloud.snow.fill", 16)
        case 80...82: return ("Averses", "cloud.rain.fill", 3)
        case 95: return ("Orage", "cloud.bolt.fill", 4)
        case 96, 99: return ("Orage et grêle", "cloud.bolt.rain.fill", 5)
        default: return ("Inconnu", "cloud.fill", 0x63)
        }
    }
}

@MainActor
final class OutilsFeature: WatchFeature, ObservableObject {
    enum Erreur: LocalizedError {
        case absente, refus(Int), internet, ville

        var errorDescription: String? {
            switch self {
            case .absente: return "Ta montre ne propose pas cette fonction."
            case .refus(let code): return String(format: "La montre a refusé (0x%X).", code)
            case .internet: return "Météo injoignable. Vérifie Internet."
            case .ville: return "Ville introuvable."
            }
        }
    }

    @Published private(set) var reveils: [Reveil] = []
    @Published private(set) var reveilsLus = false
    @Published private(set) var seances: [Seance] = []
    @Published private(set) var seancesLues = false
    @Published private(set) var meteo: Meteo?
    @Published private(set) var meteoEnvoyee: Date?
    @Published private(set) var ville: Ville? = UserDefaults.standard.data(forKey: "outilsVille")
        .flatMap { try? JSONDecoder().decode(Ville.self, from: $0) }
    @Published private(set) var occupe = false
    @Published private(set) var telephoneSonne = false
    @Published private(set) var montreSonne = false
    @Published var message: String?

    private weak var host: WatchFeatureHost?
    private var commandes: [UInt8: [UInt8]] = [:]
    private var capacites: [UInt8] = []
    private var demarrage: Task<Void, Never>?
    private var envoiMeteo = false
    private var lecteur: AVAudioPlayer?

    var watchPackages: [String] { [] }

    func attach(to host: WatchFeatureHost) { self.host = host }

    func watchPaired() {
        demarrage?.cancel()
        demarrage = Task { [weak self] in
            // Les photos passent d'abord : la montre attend peut-etre deja une page.
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled, let self else { return }
            do {
                try await self.lireCommandes()
                if self.ville != nil { try await self.envoyerMeteo() }
            } catch {
                self.host?.log(.error, "Outils : \(error)")
            }
        }
    }

    func connectionLost() {
        demarrage?.cancel()
        commandes = [:]
        capacites = []
        montreSonne = false
        arreterSonnerie(prevenir: false)
    }

    func handle(_ message: [String: Any], from package: String) async -> Bool { false }

    /// Ce que la montre envoie d'elle-meme.
    func paquetRecu(_ service: UInt8, _ commande: UInt8, _ contenu: HuaweiTLV?) {
        if service == 0x0B, commande == 0x01 {
            if (contenu?.int(0x01) ?? 0) != 0 { sonner() } else { arreterSonnerie(prevenir: false) }
        } else if service == 0x0F, commande == 0x04 {
            if contenu?.int(0x7F) == 0x186AA {
                guard ville != nil else { return }
                host?.inBackground("Meteo") { [weak self] in try? await self?.envoyerMeteo() }
            } else {
                host?.envoyerPaquet(0x0F, 0x04, HuaweiTLV().with(0x01, .bigEndian(UInt32(100_000))), chiffre: false)
            }
        }
    }

    // MARK: - Dialogue

    private func lireCommandes() async throws {
        guard commandes.isEmpty, let host else { return }
        commandes = try await host.commandesMontre([
            (service: 0x01, commands: [0x09]),
            (service: 0x07, commands: [0x16, 0x17, 0x1D, 0x24]),
            (service: 0x08, commands: [0x01, 0x03]),
            (service: 0x0F, commands: [0x01, 0x05, 0x06, 0x08, 0x0A]),
            (service: 0x17, commands: [0x07, 0x08]),
        ])
        capacites = (try? await host.capacitesMontre()) ?? []
        let liste = commandes.sorted { $0.key < $1.key }
            .map { String(format: "%02X:", $0.key) + $0.value.map { String(format: "%02X", $0) }.joined(separator: ",") }
        host.log(.info, "Outils : commandes " + liste.joined(separator: " "))
    }

    private func accepte(_ service: UInt8, _ commande: UInt8) -> Bool { commandes[service]?.contains(commande) == true }

    private func capacite(_ numero: Int) -> Bool {
        numero / 8 < capacites.count && capacites[numero / 8] & (1 << UInt8(numero % 8)) != 0
    }

    @discardableResult
    private func demander(_ service: UInt8, _ commande: UInt8, _ contenu: HuaweiTLV, _ nom: String) async throws -> HuaweiTLV {
        guard let host, host.isPaired else { throw Erreur.absente }
        let reponse = try await host.demander(service, commande, contenu, nom: nom) ?? HuaweiTLV()
        if let code = reponse.int(0x7F), code != 0x186A0, code != 0x186A3 { throw Erreur.refus(code) }
        return reponse
    }

    /// Lance une action de l'interface : une seule a la fois, et l'erreur s'affiche.
    func faire(_ action: @escaping @MainActor () async throws -> Void) {
        guard !occupe else { return }
        occupe = true
        message = nil
        Task {
            do { try await action() } catch {
                message = (error as? LocalizedError)?.errorDescription ?? "La montre n’a pas répondu."
                host?.log(.error, "Outils : \(error)")
            }
            occupe = false
        }
    }

    private func dans(_ contenu: HuaweiTLV, _ balise: UInt8) -> HuaweiTLV? {
        contenu.value(balise).flatMap { try? HuaweiTLV.parse($0) }
    }

    // MARK: - Reveils (service 08)

    func lireReveils() async throws {
        try await lireCommandes()
        guard accepte(0x08, 0x03) else { throw Erreur.absente }
        let reponse = try await demander(0x08, 0x03, HuaweiTLV().with(0x01), "Réveils")
        let liste: [(tag: UInt8, value: [UInt8])] = (dans(reponse, 0x81)?.items ?? []).filter { $0.tag == 0x82 }
        let lus: [Reveil] = liste.compactMap { element -> Reveil? in
            guard let r = try? HuaweiTLV.parse(element.value), let place = r.int(0x03), (1...5).contains(place), let horaire = r.int(0x05),
                  horaire >> 8 < 24, horaire & 0xFF < 60 else { return nil } // une place sans horaire est vide
            return Reveil(id: place, actif: r.int(0x04) == 1, heure: horaire >> 8, minute: horaire & 0xFF, jours: (r.int(0x06) ?? 0) & 127,
                          nom: r.value(0x07).map { String(decoding: $0, as: UTF8.self) } ?? "Réveil")
        }
        reveils = lus.sorted { $0.id < $1.id }
        reveilsLus = true
    }

    /// La montre remplace toute sa liste : on relit d'abord, pour ne pas effacer un reveil cree au poignet.
    func enregistrer(_ reveil: Reveil) async throws {
        try await lireReveils()
        try await ecrire(reveils.filter { $0.id != reveil.id } + [reveil])
    }

    func supprimer(_ reveil: Reveil) async throws {
        try await lireReveils()
        try await ecrire(reveils.filter { $0.id != reveil.id })
    }

    var placeLibre: Int? { (1...5).first { place in !reveils.contains { $0.id == place } } }

    private func ecrire(_ liste: [Reveil]) async throws {
        var contenu = HuaweiTLV()
        for r in liste.sorted(by: { $0.id < $1.id }) {
            contenu = contenu.with(0x82, HuaweiTLV().with(0x03, [UInt8(r.id)]).with(0x04, [r.actif ? 1 : 0])
                .with(0x05, [UInt8(r.heure), UInt8(r.minute)]).with(0x06, [UInt8(r.jours)]).with(0x07, Array(r.nom.utf8)).serialize())
        }
        if liste.isEmpty { contenu = contenu.with(0x82, HuaweiTLV().with(0x03, [1]).serialize()) }
        try await demander(0x08, 0x01, HuaweiTLV().with(0x81, contenu.serialize()), "Écriture des réveils")
        try await lireReveils() // ce que la montre a vraiment retenu
    }

    // MARK: - Seances de sport (service 17)

    func lireSeances() async throws {
        try await lireCommandes()
        guard accepte(0x17, 0x07) else { throw Erreur.absente }
        let fin = Date(), debut = fin.addingTimeInterval(-30 * 86400)
        let periode = HuaweiTLV().with(0x03, .bigEndian(UInt32(debut.timeIntervalSince1970))).with(0x04, .bigEndian(UInt32(fin.timeIntervalSince1970)))
        let reponse = try await demander(0x17, 0x07, HuaweiTLV().with(0x81, periode.serialize()), "Séances")
        let numeros = (dans(reponse, 0x81)?.items ?? []).filter { $0.tag == 0x85 }
            .compactMap { try? HuaweiTLV.parse($0.value) }.compactMap { $0.int(0x06) }.filter { $0 > 0 }
        var lues: [Seance] = []
        for numero in numeros.suffix(20) {
            let demande = HuaweiTLV().with(0x81, HuaweiTLV().with(0x02, .bigEndian(UInt16(truncatingIfNeeded: numero))).serialize())
            guard let total = dans(try await demander(0x17, 0x08, demande, "Séance \(numero)"), 0x81),
                  let depart = total.int(0x04), let arrivee = total.int(0x05) else { continue }
            lues.append(Seance(id: numero, type: total.int(0x14) ?? 0, debut: Date(timeIntervalSince1970: TimeInterval(depart)),
                               fin: Date(timeIntervalSince1970: TimeInterval(arrivee)), calories: total.int(0x06),
                               distance: total.int(0x07), pas: total.int(0x08)))
        }
        seances = lues.sorted { $0.debut > $1.debut }
        seancesLues = true
    }

    // MARK: - Capteurs

    func etat(_ capteur: Capteur) -> Bool? { UserDefaults.standard.object(forKey: "outilsCapteur." + capteur.rawValue) as? Bool }

    func regler(_ capteur: Capteur, _ actif: Bool) async throws {
        try await lireCommandes()
        let c = capteur.commande
        guard accepte(c.service, c.commande) else { throw Erreur.absente }
        try await demander(c.service, c.commande, HuaweiTLV().with(0x01, [actif ? 1 : 0]), capteur.titre)
        objectWillChange.send()
        UserDefaults.standard.set(actif, forKey: "outilsCapteur." + capteur.rawValue)
    }

    var alerteCoeur: Int { UserDefaults.standard.integer(forKey: "outilsAlerteCoeur") }

    /// Alerte au-dessus de ce rythme, au repos. 0 = coupee.
    func reglerAlerte(_ bpm: Int) async throws {
        try await lireCommandes()
        guard accepte(0x07, 0x1D) else { throw Erreur.absente }
        var contenu = HuaweiTLV().with(0x01, [bpm > 0 ? 1 : 0])
        if bpm > 0 { contenu = contenu.with(0x02, [UInt8(clamping: bpm)]) }
        try await demander(0x07, 0x1D, contenu, "Alerte cardiaque")
        objectWillChange.send()
        UserDefaults.standard.set(bpm, forKey: "outilsAlerteCoeur")
    }

    // MARK: - Trouver la montre et l'iPhone

    func trouverMontre() async throws {
        try await lireCommandes()
        guard capacite(79), capacite(83) else {
            host?.notify(title: "Je suis là !", text: "Ton iPhone te cherche.") // au moins, elle vibre
            return
        }
        let debut = !montreSonne
        let ordre = HuaweiTLV().with(0x05, .bigEndian(UInt32(900_100_002))).with(0x06, [debut ? 2 : 1])
        host?.envoyerPaquet(0x37, 0x01, HuaweiTLV().with(0x01, Array("hw.unitedevice.finddevice".utf8)).with(0x02, Array("findDevice".utf8))
            .with(0x83, HuaweiTLV().with(0x84, ordre.serialize()).serialize()), chiffre: true)
        montreSonne = debut
    }

    private func sonner() {
        guard !telephoneSonne else { return }
        telephoneSonne = true
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback)
            try AVAudioSession.sharedInstance().setActive(true)
            lecteur = try AVAudioPlayer(data: Self.sonnerie)
            lecteur?.numberOfLoops = -1
            lecteur?.play()
        } catch {
            host?.log(.error, "Sonnerie : \(error)")
        }
        Task { [weak self] in // jamais plus d'une minute
            try? await Task.sleep(for: .seconds(60))
            self?.arreterSonnerie(prevenir: true)
        }
    }

    func arreterSonnerie(prevenir: Bool) {
        guard telephoneSonne else { return }
        telephoneSonne = false
        lecteur?.stop()
        lecteur = nil
        if prevenir { host?.envoyerPaquet(0x0B, 0x02, HuaweiTLV().with(0x01, [2]), chiffre: true) }
    }

    /// Une seconde de son : deux bips et un silence.
    private static let sonnerie: Data = {
        let taux = 22_050
        var son = Data()
        func entier32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { son.append(contentsOf: $0) } }
        func entier16(_ v: Int) { withUnsafeBytes(of: Int16(v).littleEndian) { son.append(contentsOf: $0) } }
        son.append(contentsOf: Array("RIFF".utf8)); entier32(36 + taux * 2); son.append(contentsOf: Array("WAVEfmt ".utf8))
        entier32(16); entier16(1); entier16(1); entier32(taux); entier32(taux * 2); entier16(2); entier16(16)
        son.append(contentsOf: Array("data".utf8)); entier32(taux * 2)
        for i in 0..<taux {
            let t = Double(i) / Double(taux)
            let bip = t < 0.18 || (t > 0.28 && t < 0.46)
            entier16(bip ? Int(sin(2 * Double.pi * 1_760 * t) * 26_000) : 0)
        }
        return son
    }()

    // MARK: - Meteo (service 0F, donnees Open-Meteo)

    func choisirVille(_ nom: String) async throws {
        struct Reponse: Decodable {
            struct Lieu: Decodable { let name: String; let latitude: Double; let longitude: Double }
            let results: [Lieu]?
        }
        var adresse = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        adresse.queryItems = [.init(name: "name", value: nom), .init(name: "count", value: "1"), .init(name: "language", value: "fr")]
        guard let lieu = try await Self.lire(Reponse.self, adresse).results?.first else { throw Erreur.ville }
        // Deux decimales suffisent pour la meteo (environ 1 km).
        let choix = Ville(nom: lieu.name, latitude: (lieu.latitude * 100).rounded() / 100, longitude: (lieu.longitude * 100).rounded() / 100)
        ville = choix
        UserDefaults.standard.set(try? JSONEncoder().encode(choix), forKey: "outilsVille")
        try await envoyerMeteo()
    }

    private static func lire<T: Decodable>(_ type: T.Type, _ adresse: URLComponents) async throws -> T {
        do {
            let (donnees, reponse) = try await URLSession.shared.data(from: adresse.url!)
            guard (reponse as? HTTPURLResponse)?.statusCode == 200 else { throw Erreur.internet }
            return try JSONDecoder().decode(T.self, from: donnees)
        } catch { throw Erreur.internet }
    }

    func envoyerMeteo() async throws {
        guard let ville, !envoiMeteo else { return }
        envoiMeteo = true
        defer { envoiMeteo = false }
        var adresse = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        adresse.queryItems = [
            .init(name: "latitude", value: "\(ville.latitude)"), .init(name: "longitude", value: "\(ville.longitude)"),
            .init(name: "current", value: "temperature_2m,relative_humidity_2m,apparent_temperature,weather_code,wind_speed_10m,wind_direction_10m,uv_index"),
            .init(name: "hourly", value: "temperature_2m,weather_code,precipitation_probability,uv_index"),
            .init(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset"),
            .init(name: "timeformat", value: "unixtime"), .init(name: "timezone", value: "auto"), .init(name: "forecast_days", value: "8"),
        ]
        let m = try await Self.lire(Meteo.self, adresse)
        meteo = m
        try await lireCommandes()
        guard accepte(0x0F, 0x01) else { throw Erreur.absente }

        // Meme ordre que Gadgetbridge : debut, unite, ce que la montre sait afficher, puis les donnees.
        try await demander(0x0F, 0x09, HuaweiTLV().with(0x01, [3]), "Météo : début")
        if accepte(0x0F, 0x05) { try await demander(0x0F, 0x05, HuaweiTLV().with(0x01, [0]), "Météo : unité") }
        let sait = try await demander(0x0F, 0x02, HuaweiTLV().with(0x01), "Météo : affichage").value(0x01)?.first ?? 0
        var saitPlus = sait & 0x01 != 0 ? 0x04 : 0
        if accepte(0x0F, 0x06) { saitPlus = try await demander(0x0F, 0x06, HuaweiTLV().with(0x01), "Météo : affichage 2").int(0x01) ?? 0 }
        var astres = 0
        if accepte(0x0F, 0x0A) { astres = try await demander(0x0F, 0x0A, HuaweiTLV().with(0x01), "Météo : soleil").int(0x01) ?? 0 }
        let icones = saitPlus & 0x04 != 0, detail = capacite(0xC0)

        try await demander(0x0F, 0x01, Self.actuelle(m, ville.nom, sait: sait, saitPlus: saitPlus, detail: detail, uv: capacite(0x2F)), "Météo actuelle")
        if accepte(0x0F, 0x08) {
            try await demander(0x0F, 0x08, Self.previsions(m, sait: sait, icones: icones, detail: detail, soleil: astres & 1 != 0), "Prévisions")
        }
        meteoEnvoyee = Date()
    }

    private static func degres(_ t: Double?) -> UInt8 { UInt8(bitPattern: Int8(clamping: Int((t ?? 0).rounded()))) }
    private static func valeur(_ liste: [Double?]?, _ i: Int) -> Double { (liste?[i] ?? nil) ?? 0 }
    private static func entier(_ v: Int) -> [UInt8] { .bigEndian(UInt32(truncatingIfNeeded: v)) }

    private static func actuelle(_ m: Meteo, _ lieu: String, sait: UInt8, saitPlus: Int, detail: Bool, uv: Bool) -> HuaweiTLV {
        let a = m.current
        var ciel = HuaweiTLV()
        if saitPlus & 0x04 != 0 { ciel = ciel.with(0x02, [Meteo.description(a.weather_code).montre]) }
        if sait & 0x02 != 0 {
            let direction = Int((a.wind_direction_10m ?? 0) / 45 + 0.5) % 8
            let force = [2.0, 6, 12, 20, 29, 39, 50, 62, 75, 89, 103, 118].filter { $0 < (a.wind_speed_10m ?? 0) }.count
            ciel = ciel.with(0x03, [UInt8(direction == 0 ? 8 : direction), UInt8(force)])
        }
        var t = HuaweiTLV()
        if !ciel.items.isEmpty { t = t.with(0x81, ciel.serialize()) }
        if sait & 0x08 != 0, let mini = m.daily.temperature_2m_min.first, let maxi = m.daily.temperature_2m_max.first {
            t = t.with(0x85, HuaweiTLV().with(0x06, [degres(mini)]).with(0x07, [degres(maxi)]).serialize())
        }
        if sait & 0x10 != 0 { t = t.with(0x08, Array(lieu.utf8)) }
        if sait & 0x20 != 0 { t = t.with(0x09, [degres(a.temperature_2m)]) }
        if sait & 0x40 != 0 { t = t.with(0x0A, [0]) }
        if saitPlus & 0x01 != 0 { t = t.with(0x0C, entier(a.time)) }
        if saitPlus & 0x02 != 0 { t = t.with(0x0E, Array("Open-Meteo".utf8)) }
        if uv { t = t.with(0x0F, [UInt8(clamping: Int((a.uv_index ?? 0).rounded()))]) }
        if detail {
            t = t.with(0x10, [UInt8(clamping: Int(a.relative_humidity_2m ?? 0))]).with(0x11, entier(Int((a.wind_speed_10m ?? 0).rounded())))
                .with(0x12, entier(Int((a.apparent_temperature ?? a.temperature_2m).rounded())))
        }
        return t
    }

    private static func previsions(_ m: Meteo, sait: UInt8, icones: Bool, detail: Bool, soleil: Bool) -> HuaweiTLV {
        let maintenant = Int(Date().timeIntervalSince1970)
        var heures = HuaweiTLV()
        // Exactement 24 heures et 8 jours : certaines montres n'affichent rien sinon.
        for i in m.hourly.time.indices.filter({ m.hourly.time[$0] > maintenant }).prefix(24) {
            var h = HuaweiTLV().with(0x03, entier(m.hourly.time[i]))
            if icones { h = h.with(0x04, [Meteo.description((m.hourly.weather_code[i] ?? -1)).montre]) }
            if sait & 0x28 != 0 { h = h.with(0x05, [degres(m.hourly.temperature_2m[i])]) }
            if detail {
                h = h.with(0x06, [UInt8(clamping: Int(valeur(m.hourly.precipitation_probability, i)))])
                    .with(0x07, [UInt8(clamping: Int(valeur(m.hourly.uv_index, i).rounded()))])
            }
            heures = heures.with(0x82, h.serialize())
        }
        var jours = HuaweiTLV()
        for i in m.daily.time.indices.prefix(8) {
            var j = HuaweiTLV().with(0x12, entier(m.current.time + i * 86400))
            if icones { j = j.with(0x13, [Meteo.description(i == 0 ? m.current.weather_code : (m.daily.weather_code[i] ?? -1)).montre]) }
            if sait & 0x08 != 0 { j = j.with(0x14, [degres(m.daily.temperature_2m_max[i])]).with(0x15, [degres(m.daily.temperature_2m_min[i])]) }
            if soleil {
                if let lever = m.daily.sunrise[i], lever > 0 { j = j.with(0x16, entier(lever)) }
                if let coucher = m.daily.sunset[i], coucher > 0 { j = j.with(0x17, entier(coucher)) }
            }
            jours = jours.with(0x91, j.serialize())
        }
        return HuaweiTLV().with(0x81, heures.serialize()).with(0x90, jours.serialize())
    }
}
