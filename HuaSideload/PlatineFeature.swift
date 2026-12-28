import SwiftUI

// Extension de HuaSideload (AGPL-3.0, https://github.com/burak4arslan/huawei-watch-sideload-ios) pour Platine.
// La montre n'a pas Internet : elle envoie sa demande ici en Bluetooth, l'iPhone appelle le relais
// et renvoie la reponse en morceaux. Cote montre : montre/.../common/pont.js
// L'adresse et la cle du relais viennent de la montre : rien de secret n'est ecrit dans cette appli.

// WatchFeatures.load() trouve cette classe par son nom Objective-C.
@objc(HuaSideloadPrivateFeatures)
final class PlatineProvider: NSObject, WatchFeatureProvider {
    @MainActor func makeFeatures() -> [WatchFeature] { [LiaisonFeature(), PlatineFeature(), PhotosFeature(), RappelsFeature(), OutilsFeature()] }
}

@MainActor
final class PlatineFeature: WatchFeature {
    private weak var host: WatchFeatureHost?
    private var derniere = ""
    private let reseau: URLSession = {
        let reglages = URLSessionConfiguration.ephemeral
        reglages.timeoutIntervalForRequest = 12
        return URLSession(configuration: reglages)
    }()

    // Vide : le nom de paquet de l'appli montre est libre, on reconnait les messages a leur type.
    var watchPackages: [String] { [] }

    func attach(to host: WatchFeatureHost) {
        self.host = host
    }

    func handle(_ message: [String: Any], from package: String) async -> Bool {
        guard message["t"] as? String == "platine", let id = message["i"] as? String,
              let pont = host?.bridge(for: package) else { return false }
        // Un message Bluetooth peut etre livre deux fois : ne pas passer deux titres d'un coup.
        guard id != derniere else { return true }
        derniere = id

        guard let relais = message["u"] as? String, let cle = message["c"] as? String, let corps = message["b"] as? String,
              let url = URL(string: relais + "/api"), url.scheme == "https" else {
            pont.send(["t": "platine", "i": id, "e": "Adresse du relais incorrecte"])
            return true
        }
        var demande = URLRequest(url: url)
        demande.httpMethod = "POST"
        demande.setValue("application/json", forHTTPHeaderField: "Content-Type")
        demande.setValue("Bearer " + cle, forHTTPHeaderField: "Authorization")
        demande.httpBody = Data(corps.utf8)

        do {
            let (donnees, _) = try await reseau.data(for: demande)
            let morceaux = Self.decouper(String(decoding: donnees, as: UTF8.self))
            let messages: [[String: Any]] = morceaux.enumerated().map { rang, texte in
                ["t": "platine", "i": id, "n": morceaux.count, "k": rang, "d": texte]
            }
            let perdus = await pont.sendBatch(messages)
            if perdus > 0 { host?.log(.error, "Platine : \(perdus) morceau(x) non recu(s) par la montre") }
        } catch {
            host?.log(.error, "Platine : \(error.localizedDescription)")
            pont.send(["t": "platine", "i": id, "e": "L'iPhone n'arrive pas à joindre le relais"])
        }
        return true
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
}
