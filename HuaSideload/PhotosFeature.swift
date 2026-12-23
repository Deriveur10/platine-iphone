import Photos
import UIKit

// Extension de HuaSideload (AGPL-3.0) : toutes les photos de l'iPhone sur la montre.
// La montre demande une page de miniatures ou une photo ; l'iPhone la prepare a la bonne taille et l'envoie en Bluetooth.
// Rien ne passe par Internet, sauf les photos rangees dans iCloud, que l'iPhone recupere lui-meme.
// Cote montre : jeux/.../common/iphone.js et pages/toutes
@MainActor
final class PhotosFeature: WatchFeature {
    private struct Demande {
        let paquet: String, id: String, quoi: String, rang: Int, tour: Int, format: String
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
        // Un message Bluetooth peut etre livre deux fois.
        guard id != derniere else { return true }
        derniere = id
        host?.bridge(for: package)?.send(["t": "photos", "i": id, "recu": 1])
        let format = message["f"] as? String ?? ""
        attente = Demande(paquet: package, id: id, quoi: quoi, rang: max(0, message["n"] as? Int ?? 0),
                          tour: message["s"] as? Int == 1 ? 1 : 0, format: ["jpg", "png", "bin"].contains(format) ? format : "jpg")
        // Un seul envoi a la fois. Si on tourne vite les pages, seule la derniere demande compte.
        guard !occupe else { return true }
        occupe = true
        defer { occupe = false }
        while let demande = attente {
            attente = nil
            do {
                repondre(try await traiter(demande), a: demande)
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

    private func traiter(_ demande: Demande) async throws -> [String: Any] {
        if demande.quoi == "essai" { return try await envoyerEssais(a: demande) }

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
            var images: [UIImage?] = []
            for rang in debut..<min(debut + 9, total) {
                images.append(await charger(album.object(at: rang), taille: CGSize(width: Self.mini, height: Self.mini), remplir: true))
            }
            let planche = Self.dessiner(CGSize(width: Self.grille, height: Self.grille)) {
                for (k, image) in images.enumerated() {
                    let case_ = CGRect(x: CGFloat(k % 3) * Self.pas, y: CGFloat(k / 3) * Self.pas, width: Self.mini, height: Self.mini)
                    if let image {
                        Self.remplir(case_, avec: image)
                    } else {
                        UIColor.darkGray.setFill()
                        UIRectFill(case_)
                    }
                }
            }
            let nom = "g\(demande.tour).\(demande.format)"
            try await envoyer(planche, nom: nom, a: demande)
            let date = album.object(at: debut).creationDate?.formatted(.dateTime.month(.wide).year().locale(Locale(identifier: "fr_FR")))
            return ["n": total, "f": nom, "d": date ?? "Sans date"]

        case "photo":
            guard demande.rang < total else { return ["e": "Cette photo n'existe plus"] }
            let photo = album.object(at: demande.rang)
            let echelle = min(Self.ecran.width / CGFloat(max(photo.pixelWidth, 1)), Self.ecran.height / CGFloat(max(photo.pixelHeight, 1)))
            let taille = CGSize(width: max(1, (CGFloat(photo.pixelWidth) * echelle).rounded(.down)),
                                height: max(1, (CGFloat(photo.pixelHeight) * echelle).rounded(.down)))
            guard let image = await charger(photo, taille: taille, remplir: false) else { return ["e": "Photo illisible"] }
            let nom = "p\(demande.tour).\(demande.format)"
            try await envoyer(Self.dessiner(taille) { image.draw(in: CGRect(origin: .zero, size: taille)) }, nom: nom, a: demande)
            return ["n": total, "f": nom, "l": Int(taille.width), "h": Int(taille.height)]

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

    // La meme image dans les trois formats : on demande a la personne lequel sa montre affiche.
    private func envoyerEssais(a demande: Demande) async throws -> [String: Any] {
        for (k, format) in ["jpg", "png", "bin"].enumerated() {
            let taille = CGSize(width: Self.mini, height: Self.mini)
            let image = Self.dessiner(taille) {
                UIColor(red: 1, green: 0.56, blue: 0.78, alpha: 1).setFill()
                UIRectFill(CGRect(origin: .zero, size: taille))
                let texte = "\(k + 1)" as NSString
                let style: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 80), .foregroundColor: UIColor.black]
                let place = texte.size(withAttributes: style)
                texte.draw(at: CGPoint(x: (taille.width - place.width) / 2, y: (taille.height - place.height) / 2), withAttributes: style)
            }
            guard let donnees = Self.encoder(image, format: format) else { continue }
            do {
                try await host?.sendFile(donnees, name: "essai.\(format)", to: demande.paquet)
            } catch {
                // Un format refuse n'empeche pas d'essayer les autres.
                host?.log(.error, "Photos : \(format) refusé, \(error)")
            }
        }
        return ["n": 0]
    }

    private func envoyer(_ image: UIImage, nom: String, a demande: Demande) async throws {
        guard let host, let donnees = Self.encoder(image, format: demande.format) else { throw CocoaError(.fileWriteUnknown) }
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

    private static func encoder(_ image: UIImage, format: String) -> [UInt8]? {
        switch format {
        case "jpg": return image.jpegData(compressionQuality: 0.8).map { [UInt8]($0) }
        case "png": return image.pngData().map { [UInt8]($0) }
        default:
            // Format des images compilees de la montre : 00 01 00 00, largeur et hauteur sur 2 octets, puis bleu, vert, rouge, alpha.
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
            return [0, 1, 0, 0, UInt8(l & 0xFF), UInt8(l >> 8), UInt8(h & 0xFF), UInt8(h >> 8)] + pixels
        }
    }
}
