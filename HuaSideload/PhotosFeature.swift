import Photos
import UIKit

// Extension de HuaSideload (AGPL-3.0) : toutes les photos de l'iPhone sur la montre.
// La montre demande une page de miniatures ou une photo ; l'iPhone la prepare a la bonne taille et l'envoie en Bluetooth.
// Rien ne passe par Internet, sauf les photos rangees dans iCloud, que l'iPhone recupere lui-meme.
// Cote montre : jeux/.../common/iphone.js et pages/toutes
@MainActor
final class PhotosFeature: WatchFeature {
    private struct Demande {
        let paquet: String, id: String, quoi: String, rang: Int, tour: Int, couleur: Int, bandes: Bool
    }

    private static let ecran = CGSize(width: 408, height: 480)
    private static let mini: CGFloat = 116, pas: CGFloat = 124, grille: CGFloat = 364

    private weak var host: WatchFeatureHost?
    private var album: PHFetchResult<PHAsset>?
    private var attente: Demande?
    private var occupe = false
    private var derniere = ""

    // Vide : on reconnait les messages a leur type.
    var watchPackages: [String] { [] }

    func attach(to host: WatchFeatureHost) {
        self.host = host
    }

    func connectionLost() {
        attente = nil
    }

    func handle(_ message: [String: Any], from package: String) async -> Bool {
        guard message["t"] as? String == "photos", let id = message["i"] as? String, let quoi = message["q"] as? String else { return false }
        host?.bridge(for: package)?.send(["t": "photos", "i": id, "recu": 1])
        // Un message peut arriver deux fois, ou etre renvoye par la montre si notre « recu » s'est perdu.
        guard id != derniere else { return true }
        derniere = id
        attente = Demande(paquet: package, id: id, quoi: quoi, rang: max(0, message["n"] as? Int ?? 0),
                          tour: min(max(message["s"] as? Int ?? 0, 0), 9), couleur: message["c"] as? Int ?? 0, bandes: message["b"] as? Int == 1)
        // Un seul envoi a la fois. Si on tourne vite les pages, seule la derniere demande compte.
        guard !occupe else { return true }
        occupe = true
        defer { occupe = false }
        while let demande = attente {
            attente = nil
            do {
                // Rien a repondre si une demande plus recente a pris la place.
                if let reponse = try await traiter(demande) { repondre(reponse, a: demande) }
            } catch {
                host?.log(.error, "Photos : \(error)")
                repondre(["e": "Envoi raté"], a: demande)
            }
        }
        return true
    }

    private func repondre(_ contenu: [String: Any], a demande: Demande) {
        var message = contenu
        message["t"] = "photos"
        message["i"] = demande.id
        host?.bridge(for: demande.paquet)?.send(message)
    }

    private func traiter(_ demande: Demande) async throws -> [String: Any]? {
        if demande.quoi == "couleurs" { return try await envoyerEssais(a: demande) }

        let acces = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard acces == .authorized || acces == .limited else { return ["e": "Accès aux photos refusé"] }
        if album == nil || (demande.quoi == "grille" && demande.rang == 0) {
            let options = PHFetchOptions()
            options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
            album = PHAsset.fetchAssets(with: .image, options: options)
        }
        guard let album else { return ["e": "Photos introuvables"] }
        let total = album.count

        switch demande.quoi {
        case "grille":
            let debut = demande.rang * 9
            guard debut < total else { return ["n": total, "f": "", "d": ""] }
            let fin = min(debut + 9, total)
            let date = album.object(at: debut).creationDate?.formatted(.dateTime.month(.wide).year().locale(Locale(identifier: "fr_FR"))) ?? "Sans date"
            // Une bande par rangee de trois photos : la premiere s'affiche sans attendre les autres.
            let parBande = demande.bandes ? 3 : 9
            for (k, premier) in stride(from: debut, to: fin, by: parBande).enumerated() {
                let rangs = Array(premier..<min(premier + parBande, fin))
                var images: [UIImage?] = []
                for rang in rangs {
                    images.append(await charger(album.object(at: rang), taille: CGSize(width: Self.mini, height: Self.mini), remplir: true))
                }
                guard attente == nil else { return nil }
                let hauteur = demande.bandes ? Self.mini : Self.grille
                let planche = Self.dessiner(CGSize(width: Self.grille, height: hauteur)) {
                    for (m, image) in images.enumerated() {
                        let case_ = CGRect(x: CGFloat(m % 3) * Self.pas, y: CGFloat(m / 3) * Self.pas, width: Self.mini, height: Self.mini)
                        if let image {
                            Self.remplir(case_, avec: image)
                        } else {
                            UIColor.darkGray.setFill()
                            UIRectFill(case_)
                        }
                    }
                }
                guard demande.bandes else {
                    try await envoyer(planche, nom: "g\(demande.tour).bin", a: demande)
                    return ["n": total, "f": "g\(demande.tour).bin", "d": date]
                }
                let nom = "g\(demande.tour)\(k).bin"
                try await envoyer(planche, nom: nom, a: demande)
                repondre(["b": k, "f": nom, "n": total, "d": date, "y": k * Int(Self.pas), "h": Int(hauteur),
                          "l": Int(Self.grille), "ht": Int(Self.grille)], a: demande)
            }
            return ["n": total]

        case "photo":
            guard demande.rang < total else { return ["e": "Cette photo n'existe plus"] }
            let photo = album.object(at: demande.rang)
            let echelle = min(Self.ecran.width / CGFloat(max(photo.pixelWidth, 1)), Self.ecran.height / CGFloat(max(photo.pixelHeight, 1)))
            // Largeur multiple de 4 : la montre lit les lignes par blocs de 4 octets.
            let largeur = max(4, Int(CGFloat(photo.pixelWidth) * echelle) / 4 * 4)
            let hauteur = max(4, Int(CGFloat(photo.pixelHeight) * echelle))
            let taille = CGSize(width: largeur, height: hauteur)
            guard let image = await charger(photo, taille: taille, remplir: false) else { return ["e": "Photo illisible"] }
            guard demande.bandes else {
                let nom = "p\(demande.tour).bin"
                try await envoyer(Self.dessiner(taille) { image.draw(in: CGRect(origin: .zero, size: taille)) }, nom: nom, a: demande)
                return ["n": total, "f": nom, "l": largeur, "h": hauteur]
            }
            let pasBande = (hauteur + 3) / 4
            for k in 0..<4 {
                let y = k * pasBande
                let h = min(pasBande, hauteur - y)
                guard h > 0 else { break }
                guard attente == nil else { return nil }
                let bande = Self.dessiner(CGSize(width: largeur, height: h)) {
                    image.draw(in: CGRect(x: 0, y: -CGFloat(y), width: taille.width, height: taille.height))
                }
                let nom = "p\(demande.tour)\(k).bin"
                try await envoyer(bande, nom: nom, a: demande)
                repondre(["b": k, "f": nom, "n": total, "y": y, "h": h, "l": largeur, "ht": hauteur], a: demande)
            }
            return ["n": total]

        case "annees":
            // Rang de la premiere photo de chaque annee ; 0 pour les photos sans date.
            var annees: [[Int]] = []
            album.enumerateObjects { photo, rang, _ in
                let annee = photo.creationDate.map { Calendar.current.component(.year, from: $0) } ?? 0
                if annees.last?[0] != annee && annees.count < 50 { annees.append([annee, rang]) }
            }
            return ["n": total, "a": annees]

        default:
            return ["e": "Demande inconnue"]
        }
    }

    // Le numero des images allegees (16 bits par point) depend de la version du systeme : 3 ou 2. On envoie les deux,
    // puis l'image complete (0), et la personne dit laquelle sa montre affiche.
    private func envoyerEssais(a demande: Demande) async throws -> [String: Any] {
        for (k, couleur) in [3, 2, 0].enumerated() {
            let taille = CGSize(width: Self.mini, height: Self.mini)
            let image = Self.dessiner(taille) {
                UIColor(red: 1, green: 0.56, blue: 0.78, alpha: 1).setFill()
                UIRectFill(CGRect(origin: .zero, size: taille))
                let texte = "\(k + 1)" as NSString
                let style: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 80), .foregroundColor: UIColor.black]
                let place = texte.size(withAttributes: style)
                texte.draw(at: CGPoint(x: (taille.width - place.width) / 2, y: (taille.height - place.height) / 2), withAttributes: style)
            }
            guard var donnees = Self.encoder(image, couleur: couleur) else { continue }
            // Si la montre lit ce numero autrement, elle ne doit pas chercher des points apres la fin du fichier.
            let complet = 8 + Int(Self.mini) * Int(Self.mini) * 4
            if donnees.count < complet { donnees += [UInt8](repeating: 0, count: complet - donnees.count) }
            do {
                try await host?.sendFile(donnees, name: "c\(couleur).bin", to: demande.paquet)
            } catch {
                // Un essai refuse n'empeche pas les autres.
                host?.log(.error, "Photos : couleurs \(couleur) refusées, \(error)")
            }
        }
        return ["n": 0, "c": 1]
    }

    private func envoyer(_ image: UIImage, nom: String, a demande: Demande) async throws {
        guard let host, let donnees = Self.encoder(image, couleur: demande.couleur) else { throw CocoaError(.fileWriteUnknown) }
        let debut = Date()
        try await host.sendFile(donnees, name: nom, to: demande.paquet)
        host.log(.info, "Photos : \(nom), \(donnees.count / 1024) Ko en \(String(format: "%.1f", Date().timeIntervalSince(debut))) s")
    }

    private func charger(_ photo: PHAsset, taille: CGSize, remplir: Bool) async -> UIImage? {
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat // une seule reponse par photo
        options.resizeMode = .exact
        options.isNetworkAccessAllowed = true
        return await withCheckedContinuation { suite in
            PHImageManager.default().requestImage(for: photo, targetSize: taille, contentMode: remplir ? .aspectFill : .aspectFit, options: options) { image, _ in
                suite.resume(returning: image)
            }
        }
    }

    private static func dessiner(_ taille: CGSize, _ dessin: () -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1 // un point = un pixel de la montre
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: taille, format: format).image { _ in dessin() }
    }

    private static func remplir(_ cadre: CGRect, avec image: UIImage) {
        guard image.size.width > 0, image.size.height > 0, let contexte = UIGraphicsGetCurrentContext() else { return }
        let k = max(cadre.width / image.size.width, cadre.height / image.size.height)
        let taille = CGSize(width: image.size.width * k, height: image.size.height * k)
        contexte.saveGState()
        contexte.clip(to: cadre)
        image.draw(in: CGRect(x: cadre.midX - taille.width / 2, y: cadre.midY - taille.height / 2, width: taille.width, height: taille.height))
        contexte.restoreGState()
    }

    // Format des images compilees de la montre : couleurs, 01 00 00, largeur et hauteur sur 2 octets, puis les points.
    // couleur 0 : bleu, vert, rouge, alpha. 2 ou 3 : 16 bits par point (5 rouge, 6 vert, 5 bleu), deux fois plus leger.
    private static func encoder(_ image: UIImage, couleur: Int) -> [UInt8]? {
        guard let source = image.cgImage else { return nil }
        let l = source.width, h = source.height
        var pixels = [UInt8](repeating: 0, count: l * h * 4)
        let dessine = pixels.withUnsafeMutableBytes { zone -> Bool in
            guard let contexte = CGContext(data: zone.baseAddress, width: l, height: h, bitsPerComponent: 8, bytesPerRow: l * 4,
                                           space: CGColorSpaceCreateDeviceRGB(),
                                           bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return false }
            contexte.draw(source, in: CGRect(x: 0, y: 0, width: l, height: h))
            return true
        }
        guard dessine else { return nil }
        let leger = couleur == 2 || couleur == 3
        let entete: [UInt8] = [leger ? UInt8(couleur) : 0, 1, 0, 0, UInt8(l & 0xFF), UInt8(l >> 8), UInt8(h & 0xFF), UInt8(h >> 8)]
        guard leger else { return entete + pixels }

        // Trame 4 x 4 : sans elle, un ciel en 16 bits montre des paliers.
        let trame = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]
        var sortie = entete
        sortie.reserveCapacity(entete.count + l * h * 2)
        for y in 0..<h {
            for x in 0..<l {
                let i = (y * l + x) * 4
                let seuil = trame[(y % 4) * 4 + x % 4]
                let bleu = min(255, Int(pixels[i]) + seuil / 2) >> 3
                let vert = min(255, Int(pixels[i + 1]) + seuil / 4) >> 2
                let rouge = min(255, Int(pixels[i + 2]) + seuil / 2) >> 3
                let point = rouge << 11 | vert << 5 | bleu
                sortie.append(UInt8(point & 0xFF))
                sortie.append(UInt8(point >> 8))
            }
        }
        return sortie
    }
}
