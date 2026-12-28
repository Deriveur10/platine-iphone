import SwiftUI
import UIKit

// Extension de HuaSideload (AGPL-3.0). HuaSideload ouvre la liaison chiffree sans dire a la montre qu'un telephone
// est la : les applis de la montre recoivent alors 206 (echec de l'envoi) et rien ne part. Ces messages, repris de
// Gadgetbridge (AGPL-3.0), l'annoncent. On n'envoie PAS le compte Huawei : un compte faux ou vide peut pousser
// la montre a proposer sa reinitialisation.
extension HuaweiSession {
    /// Annonce le telephone a la montre. Renvoie une ligne par etape, pour le Journal.
    /// dejaConfiguree : HuaSideload vient d'envoyer « telephone principal », que la montre laisse sans reponse 3 secondes.
    func annoncerTelephone(nomMontre: String, dejaConfiguree: Bool) async -> [String] {
        let service: UInt8 = 0x01
        var lignes: [String] = []
        func envoyer(_ nom: String, _ commande: UInt8, _ contenu: HuaweiTLV) async {
            do {
                let reponse = try await request(service, commande, contenu, label: nom, sliced: true, timeout: 3)
                lignes.append(nom + (reponse.resultCode.map { $0 == HuaweiPacket.resultSuccess ? " : ok" : String(format: " : 0x%X", $0) } ?? " : ok"))
            } catch {
                lignes.append(nom + " : \(error)") // certaines montres ne repondent jamais a ces messages
            }
        }

        let commandes: [UInt8]
        do {
            commandes = try await supportedCommands([(service: service, commands: [0x35, 0x37, 0x3D, 0x3E, 0x3F])])[service] ?? []
        } catch {
            return ["commandes : \(error)"]
        }
        lignes.append("commandes : " + commandes.map { String(format: "%02X", $0) }.joined(separator: " "))
        var support = PairingSetup.Support()
        if commandes.contains(0x37) { support.expandCapabilities = (try? await expandCapabilities()) ?? [] }

        // Memes conditions et meme ordre que Gadgetbridge
        if support.hasCapability(182) {
            await envoyer("capacites", 0x3F, HuaweiTLV().with(0x01, [0xFD, 0xF7, 0x33, 0xFA, 0x29, 0x37]))
        }
        if support.hasCapability(PairingSetup.multiDeviceCapability) {
            if !dejaConfiguree { await envoyer("telephone principal", 0x3E, PairingSetup.setUpDeviceStatus(watchName: nomMontre)) }
            await envoyer("port", 0x3D, HuaweiTLV().with(0x01))
        }
        if commandes.contains(0x35) {
            await envoyer("connexion", 0x35, HuaweiTLV().with(0x01, [0x01]))
        }
        return lignes
    }
}

/// Annonce le telephone a chaque connexion, puis salue l'appli de la montre des qu'elle est ouverte.
@MainActor
final class LiaisonFeature: WatchFeature {
    private static let appli = "com.perso.hasard"
    private weak var host: WatchFeatureHost?
    private var travail: Task<Void, Never>?

    var watchPackages: [String] { [] }

    func attach(to host: WatchFeatureHost) {
        self.host = host
    }

    func watchPaired() {
        travail?.cancel()
        travail = Task { [weak self] in
            // Tout de suite : l'appli de la montre attend peut-etre deja.
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled, let host = self?.host else { return }
            for ligne in await host.annoncerTelephone() { host.log(.info, "Liaison : \(ligne)") }

            // La montre voit-elle l'iPhone ? On n'ecrit au Journal que ce qui change.
            var dernier = ""
            while !Task.isCancelled {
                guard let host = self?.host, host.isPaired else { return }
                if UIApplication.shared.applicationState == .active {
                    let etat = await host.saluer(Self.appli)
                    if etat != dernier { host.log(.info, "Liaison : \(Self.appli) \(etat)") }
                    dernier = etat
                    if etat == "recu" { return }
                }
                try? await Task.sleep(for: .seconds(10))
            }
        }
    }

    func connectionLost() {
        travail?.cancel()
        travail = nil
    }

    func handle(_ message: [String: Any], from package: String) async -> Bool { false }
}
