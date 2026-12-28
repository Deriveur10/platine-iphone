import EventKit
import SwiftUI

// Extension de HuaSideload (AGPL-3.0) : les rappels et les notes de l'iPhone sur la montre.
// Rappels : lus directement, avec l'accord de la personne. Notes : Apple n'ouvre pas Notes aux autres applis ; on lit
// les fichiers texte du dossier « Notes » de HuaSideload, qu'un raccourci de l'iPhone peut remplir.
// La montre demande {t:'rappels', i:id, q:'liste' | 'fait' | 'notes' | 'note', r:repere} ; la reponse part en morceaux.
// Rien ne passe par Internet et rien n'est ecrit au Journal.
@MainActor
final class RappelsFeature: WatchFeature {
    private struct Ligne: Sendable {
        let repere: String, titre: String, liste: String, date: Date?, heure: Bool
    }

    private weak var host: WatchFeatureHost?
    private let magasin = EKEventStore()
    private var dernier = ""
    // La montre renvoie un rang court plutot que le long identifiant d'Apple.
    private var reperes: [String] = []
    private var fichiers: [URL] = []

    private static var dossier: URL { URL.documentsDirectory.appending(path: "Notes", directoryHint: .isDirectory) }

    var watchPackages: [String] { [] }

    func attach(to host: WatchFeatureHost) {
        self.host = host
        try? FileManager.default.createDirectory(at: Self.dossier, withIntermediateDirectories: true)
    }

    func handle(_ message: [String: Any], from package: String) async -> Bool {
        guard message["t"] as? String == "rappels", let id = message["i"] as? String, let quoi = message["q"] as? String,
              let pont = host?.bridge(for: package) else { return false }
        guard id != dernier else { return true }
        dernier = id
        pont.send(["t": "rappels", "i": id, "recu": 1])

        let contenu: [String: Any]
        let rang = message["r"] as? Int ?? -1
        switch quoi {
        case "liste": contenu = await liste()
        case "fait": contenu = await cocher(rang)
        case "notes": contenu = notes()
        case "note": contenu = note(rang)
        default: contenu = ["e": "Demande inconnue"]
        }
        guard let donnees = try? JSONSerialization.data(withJSONObject: contenu) else { return true }
        let morceaux = PlatineFeature.decouper(String(decoding: donnees, as: UTF8.self))
        let perdus = await pont.sendBatch(morceaux.enumerated().map { rang, texte in
            ["t": "rappels", "i": id, "n": morceaux.count, "k": rang, "d": texte]
        })
        if perdus > 0 { host?.log(.error, "Rappels : \(perdus) morceau(x) non recu(s) par la montre") }
        return true
    }

    private func acces() async -> Bool {
        (try? await magasin.requestFullAccessToReminders()) ?? false
    }

    // Hors de l'acteur principal : EventKit repond sur sa propre file.
    private nonisolated static func lire(_ magasin: EKEventStore) async -> [Ligne] {
        let demande = magasin.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        return await withCheckedContinuation { suite in
            magasin.fetchReminders(matching: demande) { rappels in
                suite.resume(returning: (rappels ?? []).map { rappel in
                    Ligne(repere: rappel.calendarItemIdentifier, titre: rappel.title ?? "", liste: rappel.calendar?.title ?? "",
                          date: rappel.dueDateComponents.flatMap { Calendar.current.date(from: $0) },
                          heure: rappel.dueDateComponents?.hour != nil)
                })
            }
        }
    }

    private func liste() async -> [String: Any] {
        guard await acces() else { return ["e": "Accès aux rappels refusé"] }
        let toutes = await Self.lire(magasin)
        // Ceux qui ont une date d'abord, du plus urgent au plus lointain.
        let triees = toutes.sorted { ($0.date ?? .distantFuture, $0.titre) < ($1.date ?? .distantFuture, $1.titre) }
        let gardees = Array(triees.prefix(40))
        reperes = gardees.map(\.repere)
        let maintenant = Date()
        return ["n": toutes.count, "l": gardees.map { ligne -> [Any] in
            var quand = ""
            if let date = ligne.date {
                let jour = Date.FormatStyle(locale: Locale(identifier: "fr_FR")).day().month(.abbreviated)
                quand = Calendar.current.isDateInToday(date) ? "Aujourd’hui" : Calendar.current.isDateInTomorrow(date) ? "Demain" : date.formatted(jour)
                if ligne.heure { quand += " " + date.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).hour().minute()) }
            }
            let fin = ligne.heure ? ligne.date : ligne.date.map { Calendar.current.startOfDay(for: $0).addingTimeInterval(86_400) }
            return [String(ligne.titre.prefix(120)), quand, (fin.map { $0 < maintenant } ?? false) ? 1 : 0, String(ligne.liste.prefix(30))]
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
            return ["ok": 1]
        } catch {
            return ["e": "Rappel non modifié"]
        }
    }

    private func notes() -> [String: Any] {
        let cles: [URLResourceKey] = [.contentModificationDateKey]
        let trouves = (try? FileManager.default.contentsOfDirectory(at: Self.dossier, includingPropertiesForKeys: cles, options: .skipsHiddenFiles)) ?? []
        func date(_ f: URL) -> Date { (try? f.resourceValues(forKeys: Set(cles)))?.contentModificationDate ?? .distantPast }
        fichiers = Array(trouves.filter { ["txt", "md"].contains($0.pathExtension.lowercased()) }.sorted { date($0) > date($1) }.prefix(40))
        return ["l": fichiers.map { String($0.deletingPathExtension().lastPathComponent.prefix(80)) }]
    }

    private func note(_ rang: Int) -> [String: Any] {
        guard fichiers.indices.contains(rang), let donnees = try? Data(contentsOf: fichiers[rang]) else { return ["e": "Cette note n’existe plus"] }
        let texte = String(decoding: donnees, as: UTF8.self)
        return ["d": String(texte.prefix(4000)), "c": texte.count > 4000 ? 1 : 0]
    }
}
