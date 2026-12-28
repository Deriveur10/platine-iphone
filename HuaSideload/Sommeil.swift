import Foundation

// Lecture des fichiers de sommeil de la montre (AGPL-3.0), d'apres JoyoFit et Gadgetbridge
// (TrueSleepSequenceDataParser, SequenceDataFileParser, TruSleepParser). Aucun acces a la montre ici : c'est testable seul.

enum PhaseSommeil: Int, CaseIterable, Identifiable {
    case eveille = 4, paradoxal = 2, leger = 1, profond = 3
    var id: Int { rawValue }
    var nom: String {
        switch self {
        case .eveille: return "Éveillé"
        case .paradoxal: return "Paradoxal"
        case .leger: return "Léger"
        case .profond: return "Profond"
        }
    }
}

struct Nuit: Identifiable, Equatable {
    struct Morceau: Identifiable, Equatable {
        let debut: Date
        var fin: Date
        /// nil : la montre dit « endormi », sans donner la phase.
        let phase: PhaseSommeil?
        var id: Date { debut }
        var minutes: Int { Int(fin.timeIntervalSince(debut) / 60) }
    }

    let morceaux: [Morceau]
    var score: Int?
    var coeur: Int?
    var oxygene: Int?
    var respiration: Int?

    var id: Date { debut }
    var debut: Date { morceaux.first?.debut ?? .distantPast }
    var fin: Date { morceaux.last?.fin ?? .distantPast }
    var detaillee: Bool { morceaux.contains { $0.phase != nil } }
    var minutesDormies: Int { morceaux.filter { $0.phase != .eveille }.map(\.minutes).reduce(0, +) }
    func minutes(_ phase: PhaseSommeil) -> Int { morceaux.filter { $0.phase == phase }.map(\.minutes).reduce(0, +) }
}

enum FichierSommeil {
    static let dictionnaire = 700_013

    /// Fichier « sequence_data » : un en-tete de 32 octets, puis une fiche par nuit (en-tete, resume, detail).
    static func nuits(_ f: [UInt8], heureDuCoucher: Bool) -> [Nuit] {
        guard f.count >= 32 else { return [] }
        let type = Int(entier(f, 8, 2))
        var i = 32
        var nuits: [Nuit] = []
        while f.count - i >= 32 {
            let version = f[i + 8], typeResume = f[i + 9]
            let tailleResume = Int(entier(f, i + 10, 2)), tailleDetail = Int(entier(f, i + 12, 4))
            i += 32
            var resume: [UInt8] = []
            if version == 1 {
                guard tailleResume <= f.count - i else { break }
                resume = Array(f[i..<(i + tailleResume)])
                i += tailleResume
            }
            guard tailleDetail <= f.count - i else { break }
            let detail = Array(f[i..<(i + tailleDetail)])
            i += tailleDetail
            guard version == 1, typeResume == 2, type != 2, let nuit = lireNuit(resume, detail, heureDuCoucher: heureDuCoucher) else { continue }
            nuits.append(nuit)
        }
        return nuits
    }

    private static func lireNuit(_ resume: [UInt8], _ detail: [UInt8], heureDuCoucher: Bool) -> Nuit? {
        var champs: [Int: Int] = [:]
        for groupe in contenus(resume) {
            for champ in contenus(groupe) {
                guard let t = try? HuaweiTLV.parse(champ), let cle = t.int(0x03), let genre = t.int(0x04), let v = valeur(genre, t.value(0x05) ?? []) else { continue }
                champs[cle - 700_013_000] = v
            }
        }
        func lire(_ cle: Int, _ bornes: ClosedRange<Int>) -> Int? { champs[cle].flatMap { bornes.contains($0) ? $0 : nil } }
        let valide = champs[786] != nil
        guard let endormi = champs[686] ?? (valide ? champs[298] : nil), endormi > 0 else { return nil }
        let debut = heureDuCoucher && valide ? (champs[298] ?? endormi) : endormi

        var instant = debut / 60 * 60
        var morceaux: [Nuit.Morceau] = []
        var j = 0
        while detail.count - j >= 8 {
            // Ici, et seulement ici, l'octet faible est en premier.
            let duree = Int(detail[j]) | Int(detail[j + 1]) << 8 | Int(detail[j + 2]) << 16 | Int(detail[j + 3]) << 24
            let code = Int(detail[j + 4])
            j += 8
            guard duree > 0, code != 0, duree % 60 == 0, duree <= 86_400 else { continue }
            let phase = PhaseSommeil(rawValue: code == 5 ? 1 : code) // 5 = sieste, montree comme un sommeil leger
            let de = Date(timeIntervalSince1970: TimeInterval(instant))
            instant += duree
            let a = Date(timeIntervalSince1970: TimeInterval(instant))
            if let avant = morceaux.last, avant.phase == phase { morceaux[morceaux.count - 1].fin = a } else {
                morceaux.append(.init(debut: de, fin: a, phase: phase))
            }
        }
        guard !morceaux.isEmpty else { return nil }
        // Sans « validData », la montre remplit le score au hasard.
        return Nuit(morceaux: morceaux, score: valide ? lire(245, 1...100) : nil, coeur: lire(580, 25...220),
                    oxygene: lire(468, 50...100), respiration: lire(886, 4...60))
    }

    /// « sleep_state.bin », pour les montres qui ne donnent que les heures : debut, fin, 8 octets inconnus.
    static func plages(_ f: [UInt8]) -> [Nuit] {
        stride(from: 0, to: f.count - f.count % 16, by: 16).compactMap { i in
            func petit(_ k: Int) -> Int { Int(f[k]) | Int(f[k + 1]) << 8 | Int(f[k + 2]) << 16 | Int(f[k + 3]) << 24 }
            let debut = petit(i), fin = petit(i + 4)
            guard debut > 1_500_000_000, fin > debut, fin - debut < 86_400 else { return nil }
            return Nuit(morceaux: [.init(debut: Date(timeIntervalSince1970: TimeInterval(debut)), fin: Date(timeIntervalSince1970: TimeInterval(fin)), phase: nil)])
        }
    }

    private static func contenus(_ octets: [UInt8]) -> [[UInt8]] {
        ((try? HuaweiTLV.parse(octets))?.items ?? []).filter { $0.tag & 0x80 != 0 }.map(\.value)
    }

    private static func entier(_ f: [UInt8], _ i: Int, _ n: Int) -> UInt64 { f[i..<(i + n)].reduce(0) { $0 << 8 | UInt64($1) } }

    /// 1, 2, 4 : petit entier ; 3 : entier long ; 6 : nombre a virgule. BF800000 et les valeurs negatives veulent dire « rien ».
    private static func valeur(_ genre: Int, _ v: [UInt8]) -> Int? {
        guard !v.isEmpty else { return nil }
        switch genre {
        case 1, 2, 4:
            guard v.count <= 4, v != [0xBF, 0x80, 0, 0] else { return nil }
            let n = Int32(truncatingIfNeeded: entier(v, 0, v.count))
            return n < 0 ? nil : Int(n)
        case 3:
            guard v.count <= 8 else { return nil }
            let n = Int64(bitPattern: entier(v, 0, v.count))
            return n < 0 ? nil : Int(n)
        case 6:
            guard v.count == 8 else { return nil }
            let n = Double(bitPattern: entier(v, 0, 8))
            return n.isFinite && n >= 0 && n < 1e15 ? Int(n) : nil
        default: return nil
        }
    }
}
