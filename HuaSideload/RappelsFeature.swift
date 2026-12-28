import EventKit
import SwiftUI

// Extension de HuaSideload (AGPL-3.0, https://github.com/burak4arslan/huawei-watch-sideload-ios) : les rappels de l'iPhone sur la montre.
// La montre demande {t:'rappels', i:id, q:'liste' | 'fait', r:rang} ; la reponse part en morceaux. Elle garde la liste
// et renvoie plus tard ce qui a ete coche sans l'iPhone. Rien ne passe par Internet et rien n'est ecrit au Journal.

// WatchFeatures.load() trouve cette classe par son nom Objective-C.
@objc(HuaSideloadPrivateFeatures)
final class RappelsProvider: NSObject, WatchFeatureProvider {
    @MainActor func makeFeatures() -> [WatchFeature] { [LiaisonFeature(), RappelsFeature()] }
}

@MainActor
final class RappelsFeature: WatchFeature, ObservableObject {
    struct Ligne: Sendable, Identifiable {
        let id: String, titre: String, liste: String, date: Date?, heure: Bool

        var quand: String {
            guard let date else { return "" }
            let francais = Locale(identifier: "fr_FR")
            let jour = Date.FormatStyle(locale: francais).day().month(.abbreviated)
            let texte = Calendar.current.isDateInToday(date) ? "Aujourd’hui" : Calendar.current.isDateInTomorrow(date) ? "Demain" : date.formatted(jour)
            return heure ? texte + " " + date.formatted(Date.FormatStyle(locale: francais).hour().minute()) : texte
        }
        // Sans heure, le rappel vaut toute la journee.
        var enRetard: Bool {
            guard let date else { return false }
            return (heure ? date : Calendar.current.startOfDay(for: date).addingTimeInterval(86_400)) < Date()
        }
    }

    @Published private(set) var lignes: [Ligne] = []
    @Published private(set) var refuse = false
    @Published private(set) var lu = false
    @Published private(set) var envoyeA = UserDefaults.standard.object(forKey: "RappelsEnvoyes") as? Date

    private static let maximum = 60
    private weak var host: WatchFeatureHost?
    private let magasin = EKEventStore()
    private var dernier = ""
    // La montre renvoie un rang court plutot que le long identifiant d'Apple.
    private var reperes: [String] = []

    var watchPackages: [String] { [] }

    func attach(to host: WatchFeatureHost) { self.host = host }

    func handle(_ message: [String: Any], from package: String) async -> Bool {
        guard message["t"] as? String == "rappels", let id = message["i"] as? String, let quoi = message["q"] as? String,
              let pont = host?.bridge(for: package) else { return false }
        guard id != dernier else { return true }
        dernier = id
        pont.send(["t": "rappels", "i": id, "recu": 1])

        let contenu: [String: Any]
        switch quoi {
        case "liste": contenu = await liste()
        case "fait": contenu = await cocher(message["r"] as? Int ?? -1)
        default: contenu = ["e": "Demande inconnue"]
        }
        guard let donnees = try? JSONSerialization.data(withJSONObject: contenu) else { return true }
        let morceaux = Self.decouper(String(decoding: donnees, as: UTF8.self))
        let perdus = await pont.sendBatch(morceaux.enumerated().map { rang, texte in
            ["t": "rappels", "i": id, "n": morceaux.count, "k": rang, "d": texte]
        })
        if perdus > 0 {
            host?.log(.error, "Rappels : \(perdus) morceau(x) non recu(s) par la montre")
        } else if contenu["l"] != nil {
            envoyeA = Date()
            UserDefaults.standard.set(envoyeA, forKey: "RappelsEnvoyes")
        }
        return true
    }

    /// Pour l'ecran de l'iPhone.
    func actualiser() async {
        guard await acces() else { return }
        lignes = Self.trier(await Self.lire(magasin))
        lu = true
    }

    private func acces() async -> Bool {
        let ok = (try? await magasin.requestFullAccessToReminders()) ?? false
        refuse = !ok
        return ok
    }

    // Hors de l'acteur principal : EventKit repond sur sa propre file.
    private nonisolated static func lire(_ magasin: EKEventStore) async -> [Ligne] {
        let demande = magasin.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        return await withCheckedContinuation { suite in
            magasin.fetchReminders(matching: demande) { rappels in
                suite.resume(returning: (rappels ?? []).map { rappel in
                    Ligne(id: rappel.calendarItemIdentifier, titre: rappel.title ?? "", liste: rappel.calendar?.title ?? "",
                          date: rappel.dueDateComponents.flatMap { Calendar.current.date(from: $0) },
                          heure: rappel.dueDateComponents?.hour != nil)
                })
            }
        }
    }

    // Ceux qui ont une date d'abord, du plus urgent au plus lointain.
    private static func trier(_ liste: [Ligne]) -> [Ligne] {
        liste.sorted { ($0.date ?? .distantFuture, $0.titre) < ($1.date ?? .distantFuture, $1.titre) }
    }

    /// « AAAAMMJJ » ou « AAAAMMJJHHMM », a l'heure de l'iPhone : la montre recalcule elle-meme « Aujourd'hui » et les retards.
    private static func code(_ date: Date, heure: Bool) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let jour = String(format: "%04d%02d%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
        return heure ? jour + String(format: "%02d%02d", c.hour ?? 0, c.minute ?? 0) : jour
    }

    private func liste() async -> [String: Any] {
        guard await acces() else { return ["e": "Accès aux rappels refusé"] }
        lignes = Self.trier(await Self.lire(magasin))
        lu = true
        let gardees = Array(lignes.prefix(Self.maximum))
        reperes = gardees.map(\.id)
        return ["n": lignes.count, "h": Self.code(Date(), heure: true), "l": gardees.map { ligne -> [Any] in
            [String(ligne.titre.prefix(120)), ligne.quand, ligne.enRetard ? 1 : 0, String(ligne.liste.prefix(30)),
             String(ligne.id.prefix(8)), ligne.date.map { Self.code($0, heure: ligne.heure) } ?? ""]
        }]
    }

    private func cocher(_ rang: Int) async -> [String: Any] {
        guard await acces() else { return ["e": "Accès aux rappels refusé"] }
        guard reperes.indices.contains(rang), let rappel = magasin.calendarItem(withIdentifier: reperes[rang]) as? EKReminder else {
            return ["e": "Ce rappel n’existe plus"]
        }
        rappel.isCompleted = true
        do {
            try magasin.save(rappel, commit: true)
            lignes.removeAll { $0.id == reperes[rang] }
            return ["ok": 1]
        } catch {
            return ["e": "Rappel non modifié"]
        }
    }

    // La montre accepte 1000 octets par message, enveloppe JSON comprise.
    static func decouper(_ texte: String, limite: Int = 700) -> [String] {
        var morceaux: [String] = []
        var courant = String.UnicodeScalarView()
        var poids = 0
        for c in texte.unicodeScalars {
            let p: Int
            if c == "\"" || c == "\\" || c == "/" {
                p = 2
            } else if c.value < 32 {
                p = 6
            } else {
                p = String(c).utf8.count
            }
            if poids + p > limite {
                morceaux.append(String(courant))
                courant = String.UnicodeScalarView()
                poids = 0
            }
            courant.append(c)
            poids += p
        }
        morceaux.append(String(courant))
        return morceaux
    }

    #if targetEnvironment(simulator)
    func exemples(refus: Bool) {
        refuse = refus
        lu = true
        let jour = Calendar.current.startOfDay(for: Date())
        envoyeA = refus ? nil : jour.addingTimeInterval(9 * 3600)
        lignes = refus ? [] : [
            Ligne(id: "1", titre: "Rendre le livre à la bibliothèque", liste: "Perso", date: jour.addingTimeInterval(-86_400), heure: false),
            Ligne(id: "2", titre: "Appeler le dentiste", liste: "Perso", date: jour.addingTimeInterval(86_340), heure: true),
            Ligne(id: "3", titre: "Acheter du pain, du lait et de quoi faire un gâteau", liste: "Courses", date: jour.addingTimeInterval(86_400), heure: false),
            Ligne(id: "4", titre: "Trouver un cadeau", liste: "Famille", date: nil, heure: false),
        ]
    }
    #endif
}
