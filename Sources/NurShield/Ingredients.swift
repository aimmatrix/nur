// Bundled ingredient / E-number list for check_ingredients. A guide, not a fatwa: scholars differ
// on some items (noted), and the source of many additives can only be confirmed by the maker.
import Foundation

public enum IngredientStatus: String, Codable, Sendable, Comparable {
    case haram
    case doubtful   // mushbooh: depends on the source
    case halal

    var rank: Int { switch self { case .haram: return 0; case .doubtful: return 1; case .halal: return 2 } }
    public static func < (a: Self, b: Self) -> Bool { a.rank < b.rank }
}

public struct IngredientInfo: Codable, Sendable, Hashable {
    public var name: String
    public var status: IngredientStatus
    public var note: String
}

public struct IngredientFinding: Codable, Sendable, Hashable {
    public var match: String
    public var name: String
    public var status: IngredientStatus
    public var note: String
}

public struct IngredientReport: Codable, Sendable {
    public enum Overall: String, Codable, Sendable { case haram, doubtful, noConcernsFound = "no_concerns_found", nothingRecognised = "nothing_recognised" }
    public var overall: Overall
    public var findings: [IngredientFinding]
    public var summary: String
    public var disclaimer = "This is a guide from a bundled list, not a fatwa. When an item is doubtful, check with the maker or look for a halal certificate."
}

public enum IngredientDatabase {
    // MARK: E-numbers
    static let eNumbers: [String: IngredientInfo] = {
        func i(_ n: String, _ s: IngredientStatus, _ note: String) -> IngredientInfo { IngredientInfo(name: n, status: s, note: note) }
        let list: [(String, IngredientInfo)] = [
            ("E100", i("Curcumin", .halal, "From turmeric.")),
            ("E101", i("Riboflavin (vitamin B2)", .halal, "Usually synthetic or plant-based.")),
            ("E102", i("Tartrazine", .halal, "Synthetic colour.")),
            ("E104", i("Quinoline yellow", .halal, "Synthetic colour.")),
            ("E110", i("Sunset yellow", .halal, "Synthetic colour.")),
            ("E120", i("Carmine / cochineal", .haram, "Made from crushed insects. Most scholars (Hanafi and others) treat it as haram; some Maliki scholars allow it.")),
            ("E122", i("Carmoisine", .halal, "Synthetic colour.")),
            ("E124", i("Ponceau 4R", .halal, "Synthetic colour.")),
            ("E129", i("Allura red", .halal, "Synthetic colour.")),
            ("E132", i("Indigo carmine", .halal, "Synthetic colour (not related to E120).")),
            ("E133", i("Brilliant blue", .halal, "Synthetic colour.")),
            ("E140", i("Chlorophyll", .halal, "From plants.")),
            ("E150A", i("Plain caramel", .halal, "From sugar.")),
            ("E150D", i("Sulphite ammonia caramel", .halal, "From sugar.")),
            ("E153", i("Vegetable carbon", .doubtful, "Usually plant charcoal, but can be made from animal bone.")),
            ("E160A", i("Beta-carotene", .halal, "Plant or synthetic; check the carrier if it is in a gelatin capsule.")),
            ("E160C", i("Paprika extract", .halal, "From paprika.")),
            ("E162", i("Beetroot red", .halal, "From beetroot.")),
            ("E170", i("Calcium carbonate", .halal, "Mineral.")),
            ("E200", i("Sorbic acid", .halal, "Synthetic preservative.")),
            ("E202", i("Potassium sorbate", .halal, "Synthetic preservative.")),
            ("E211", i("Sodium benzoate", .halal, "Synthetic preservative.")),
            ("E220", i("Sulphur dioxide", .halal, "Preservative.")),
            ("E250", i("Sodium nitrite", .halal, "Preservative; its presence often means cured meat, so check the meat itself.")),
            ("E270", i("Lactic acid", .halal, "Usually from fermenting sugar; rarely from whey.")),
            ("E296", i("Malic acid", .halal, "Synthetic or fruit.")),
            ("E300", i("Ascorbic acid (vitamin C)", .halal, "Synthetic or plant.")),
            ("E306", i("Tocopherols (vitamin E)", .halal, "Plant oils.")),
            ("E322", i("Lecithin", .halal, "Usually soy or sunflower; rarely egg (also halal).")),
            ("E325", i("Sodium lactate", .halal, "Usually from fermenting sugar.")),
            ("E330", i("Citric acid", .halal, "From fermentation of sugar.")),
            ("E331", i("Sodium citrates", .halal, "From citric acid.")),
            ("E334", i("Tartaric acid", .doubtful, "Often a by-product of wine making. Many scholars allow it after the change of state (istihala); some avoid it.")),
            ("E400", i("Alginic acid", .halal, "From seaweed.")),
            ("E406", i("Agar", .halal, "From seaweed.")),
            ("E407", i("Carrageenan", .halal, "From seaweed.")),
            ("E410", i("Locust bean gum", .halal, "From carob seeds.")),
            ("E412", i("Guar gum", .halal, "From guar beans.")),
            ("E414", i("Gum arabic", .halal, "From acacia trees.")),
            ("E415", i("Xanthan gum", .halal, "From fermentation.")),
            ("E420", i("Sorbitol", .halal, "From plants.")),
            ("E422", i("Glycerol / glycerine", .doubtful, "Can be from plants, synthetic, or animal fat (including pork).")),
            ("E430", i("Polyoxyethylene stearate", .doubtful, "Stearic acid can be animal-derived.")),
            ("E431", i("Polyoxyethylene (40) stearate", .doubtful, "Stearic acid can be animal-derived.")),
            ("E432", i("Polysorbate 20", .doubtful, "The fatty acid can be animal-derived.")),
            ("E433", i("Polysorbate 80", .doubtful, "The fatty acid can be animal-derived.")),
            ("E434", i("Polysorbate 40", .doubtful, "The fatty acid can be animal-derived.")),
            ("E435", i("Polysorbate 60", .doubtful, "The fatty acid can be animal-derived.")),
            ("E436", i("Polysorbate 65", .doubtful, "The fatty acid can be animal-derived.")),
            ("E440", i("Pectin", .halal, "From fruit.")),
            ("E441", i("Gelatine", .doubtful, "Haram if from pork or from animals not slaughtered Islamically. Halal only when the source is stated (fish, or halal-certified beef).")),
            ("E450", i("Diphosphates", .halal, "Mineral.")),
            ("E460", i("Cellulose", .halal, "From plants.")),
            ("E466", i("Carboxymethyl cellulose", .halal, "From plants.")),
            ("E470A", i("Salts of fatty acids", .doubtful, "Fatty acids can be animal-derived.")),
            ("E470B", i("Magnesium salts of fatty acids", .doubtful, "Fatty acids can be animal-derived.")),
            ("E471", i("Mono- and diglycerides of fatty acids", .doubtful, "Can come from plant oil or animal fat (including pork). Look for \"vegetable\" or a halal mark.")),
            ("E472A", i("Acetic acid esters of mono/diglycerides", .doubtful, "Same as E471: depends on the fat source.")),
            ("E472B", i("Lactic acid esters of mono/diglycerides", .doubtful, "Depends on the fat source.")),
            ("E472C", i("Citric acid esters of mono/diglycerides", .doubtful, "Depends on the fat source.")),
            ("E472E", i("DATEM", .doubtful, "Depends on the fat source.")),
            ("E473", i("Sucrose esters of fatty acids", .doubtful, "Depends on the fat source.")),
            ("E475", i("Polyglycerol esters of fatty acids", .doubtful, "Depends on the fat source.")),
            ("E476", i("Polyglycerol polyricinoleate (PGPR)", .halal, "From castor oil.")),
            ("E477", i("Propylene glycol esters of fatty acids", .doubtful, "Depends on the fat source.")),
            ("E481", i("Sodium stearoyl lactylate", .doubtful, "Stearic acid can be animal-derived.")),
            ("E482", i("Calcium stearoyl lactylate", .doubtful, "Stearic acid can be animal-derived.")),
            ("E491", i("Sorbitan monostearate", .doubtful, "Stearic acid can be animal-derived.")),
            ("E492", i("Sorbitan tristearate", .doubtful, "Stearic acid can be animal-derived.")),
            ("E500", i("Sodium carbonates (baking soda)", .halal, "Mineral.")),
            ("E503", i("Ammonium carbonates", .halal, "Mineral.")),
            ("E542", i("Edible bone phosphate", .doubtful, "Made from animal bones; halal only from halal-slaughtered animals.")),
            ("E570", i("Stearic acid", .doubtful, "Can be plant or animal fat.")),
            ("E572", i("Magnesium stearate", .doubtful, "Can be plant or animal fat.")),
            ("E621", i("Monosodium glutamate (MSG)", .halal, "From fermentation.")),
            ("E627", i("Disodium guanylate", .doubtful, "Usually yeast or fish, sometimes meat.")),
            ("E631", i("Disodium inosinate", .doubtful, "Often from meat or fish; sometimes from pork.")),
            ("E635", i("Disodium ribonucleotides", .doubtful, "Contains E631: source can be animal.")),
            ("E901", i("Beeswax", .halal, "From bees.")),
            ("E903", i("Carnauba wax", .halal, "From palm leaves.")),
            ("E904", i("Shellac", .doubtful, "Insect resin. Many scholars allow it; some avoid it.")),
            ("E920", i("L-cysteine", .doubtful, "Can be made from human hair or duck/pig feathers, or by fermentation. Ask the maker.")),
            ("E951", i("Aspartame", .halal, "Synthetic sweetener.")),
            ("E955", i("Sucralose", .halal, "Synthetic sweetener.")),
            ("E960", i("Steviol glycosides", .halal, "From stevia.")),
            ("E1105", i("Lysozyme", .halal, "From egg white.")),
            ("E1422", i("Acetylated distarch adipate", .halal, "Modified starch.")),
            ("E1510", i("Ethanol", .haram, "Alcohol. Many scholars tolerate tiny traces from natural fermentation or as a flavour carrier; added alcohol is haram.")),
            ("E1518", i("Glyceryl triacetate", .doubtful, "Glycerol can be animal-derived.")),
        ]
        return Dictionary(uniqueKeysWithValues: list)
    }()

    // MARK: Words (longest phrase wins: "fish gelatine" before "gelatine")
    static let words: [(phrase: String, info: IngredientInfo)] = {
        func i(_ n: String, _ s: IngredientStatus, _ note: String) -> IngredientInfo { IngredientInfo(name: n, status: s, note: note) }
        return [
            ("pork gelatine", i("Pork gelatine", .haram, "From pigs.")),
            ("pork gelatin", i("Pork gelatine", .haram, "From pigs.")),
            ("porcine gelatine", i("Pork gelatine", .haram, "From pigs.")),
            ("porcine gelatin", i("Pork gelatine", .haram, "From pigs.")),
            ("halal gelatine", i("Halal gelatine", .halal, "Halal if it is really certified; check the mark.")),
            ("halal gelatin", i("Halal gelatine", .halal, "Halal if it is really certified; check the mark.")),
            ("fish gelatine", i("Fish gelatine", .halal, "From fish.")),
            ("fish gelatin", i("Fish gelatine", .halal, "From fish.")),
            ("bovine gelatine", i("Beef gelatine", .doubtful, "Halal only if the cattle were slaughtered Islamically.")),
            ("bovine gelatin", i("Beef gelatine", .doubtful, "Halal only if the cattle were slaughtered Islamically.")),
            ("beef gelatine", i("Beef gelatine", .doubtful, "Halal only if the cattle were slaughtered Islamically.")),
            ("beef gelatin", i("Beef gelatine", .doubtful, "Halal only if the cattle were slaughtered Islamically.")),
            ("gelatine", i("Gelatine", .doubtful, "Often from pork. Halal only when the source is stated (fish, or halal-certified beef).")),
            ("gelatin", i("Gelatine", .doubtful, "Often from pork. Halal only when the source is stated (fish, or halal-certified beef).")),
            ("collagen", i("Collagen", .doubtful, "Can be from pork, beef or fish.")),
            ("pork", i("Pork", .haram, "Pig meat.")),
            ("pig", i("Pig", .haram, "Pig.")),
            ("bacon", i("Bacon", .haram, "Pork.")),
            ("ham", i("Ham", .haram, "Pork.")),
            ("lard", i("Lard", .haram, "Pork fat.")),
            ("pancetta", i("Pancetta", .haram, "Pork.")),
            ("prosciutto", i("Prosciutto", .haram, "Pork.")),
            ("chorizo", i("Chorizo", .doubtful, "Usually pork; halal versions are made from beef or chicken.")),
            ("salami", i("Salami", .doubtful, "Usually pork; halal versions exist.")),
            ("pepperoni", i("Pepperoni", .doubtful, "Often pork or pork/beef; halal versions exist.")),
            ("animal fat", i("Animal fat", .doubtful, "Source animal and slaughter unknown.")),
            ("animal shortening", i("Animal shortening", .doubtful, "Source animal and slaughter unknown.")),
            ("suet", i("Suet", .doubtful, "Beef or mutton fat; halal only if slaughtered Islamically.")),
            ("tallow", i("Tallow", .doubtful, "Animal fat; halal only if slaughtered Islamically.")),
            ("alcohol", i("Alcohol", .haram, "Intoxicant.")),
            ("ethanol", i("Ethanol", .haram, "Alcohol.")),
            ("wine vinegar", i("Wine vinegar", .halal, "Most scholars hold that vinegar made from wine is halal (it has changed state).")),
            ("wine", i("Wine", .haram, "Alcohol.")),
            ("beer", i("Beer", .haram, "Alcohol.")),
            ("rum", i("Rum", .haram, "Alcohol.")),
            ("brandy", i("Brandy", .haram, "Alcohol.")),
            ("sherry", i("Sherry", .haram, "Alcohol.")),
            ("liqueur", i("Liqueur", .haram, "Alcohol.")),
            ("whisky", i("Whisky", .haram, "Alcohol.")),
            ("whiskey", i("Whiskey", .haram, "Alcohol.")),
            ("vodka", i("Vodka", .haram, "Alcohol.")),
            ("mirin", i("Mirin", .haram, "Rice wine.")),
            ("sake", i("Sake", .haram, "Rice wine.")),
            ("cochineal", i("Cochineal / carmine", .haram, "Insect colour (E120). Most scholars avoid it; some Maliki scholars allow it.")),
            ("carmine", i("Cochineal / carmine", .haram, "Insect colour (E120). Most scholars avoid it; some Maliki scholars allow it.")),
            ("shellac", i("Shellac", .doubtful, "Insect resin (E904). Many scholars allow it.")),
            ("l-cysteine", i("L-cysteine", .doubtful, "Can be from hair or feathers (E920).")),
            ("animal rennet", i("Animal rennet", .doubtful, "From calf stomach; halal only if slaughtered Islamically.")),
            ("microbial rennet", i("Microbial rennet", .halal, "Not from animals.")),
            ("vegetarian rennet", i("Vegetarian rennet", .halal, "Not from animals.")),
            ("rennet", i("Rennet", .doubtful, "Can be animal (calf) or microbial; ask the maker.")),
            ("pepsin", i("Pepsin", .doubtful, "Enzyme often from pigs.")),
            ("whey", i("Whey", .doubtful, "Halal if the cheese used microbial or halal rennet.")),
            ("mono- and diglycerides", i("Mono- and diglycerides (E471)", .doubtful, "Depends on the fat source.")),
            ("mono and diglycerides", i("Mono- and diglycerides (E471)", .doubtful, "Depends on the fat source.")),
            ("vegetable glycerine", i("Vegetable glycerine", .halal, "From plants.")),
            ("vegetable glycerin", i("Vegetable glycerine", .halal, "From plants.")),
            ("glycerine", i("Glycerine (E422)", .doubtful, "Can be plant, synthetic or animal.")),
            ("glycerin", i("Glycerine (E422)", .doubtful, "Can be plant, synthetic or animal.")),
            ("glycerol", i("Glycerine (E422)", .doubtful, "Can be plant, synthetic or animal.")),
            ("emulsifier", i("Emulsifier (unspecified)", .doubtful, "Many emulsifiers can be animal-derived when the source is not given.")),
            ("natural flavouring", i("Natural flavouring", .doubtful, "May use alcohol as a carrier or contain animal extracts.")),
            ("natural flavoring", i("Natural flavouring", .doubtful, "May use alcohol as a carrier or contain animal extracts.")),
            ("vanilla extract", i("Vanilla extract", .doubtful, "Usually made with alcohol. Many scholars allow the tiny amount left in food; some avoid it.")),
            ("stearic acid", i("Stearic acid (E570)", .doubtful, "Can be plant or animal.")),
            ("bone char", i("Bone char", .doubtful, "From animal bones (used to refine some sugar).")),
            ("soy lecithin", i("Soy lecithin", .halal, "From soy.")),
            ("sunflower lecithin", i("Sunflower lecithin", .halal, "From sunflower.")),
            ("lecithin", i("Lecithin (E322)", .halal, "Usually soy or sunflower.")),
            ("pectin", i("Pectin", .halal, "From fruit.")),
            ("agar", i("Agar", .halal, "From seaweed.")),
            ("beeswax", i("Beeswax", .halal, "From bees.")),
        ]
    }()

    private static let wordMatcher = PhraseMatcher(words.map(\.phrase))
    private static let wordLookup: [String: IngredientInfo] = Dictionary(words.map { ($0.phrase, $0.info) }, uniquingKeysWith: { a, _ in a })
    private static let eRegex = try! NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}])[Ee][\\s\\-]?(\\d{3,4})(?:\\s?\\(?([a-fA-F]|i{1,3}|iv)\\)?(?![\\p{L}]))?(?![\\p{N}])")

    public static func lookup(_ text: String) -> IngredientReport {
        var findings: [IngredientFinding] = []
        var seen = Set<String>()

        // E-numbers
        let ns = NSRange(text.startIndex..., in: text)
        for m in eRegex.matches(in: text, range: ns) {
            guard let numR = Range(m.range(at: 1), in: text), let whole = Range(m.range, in: text) else { continue }
            var code = "E" + text[numR]
            var info = eNumbers[code]
            if let sufR = Range(m.range(at: 2), in: text) {
                let suffix = text[sufR].uppercased()
                if suffix.count == 1, let withSuffix = eNumbers[code + suffix] { code += suffix; info = withSuffix }
            }
            if info == nil, let family = eNumbers.first(where: { $0.key.hasPrefix(code) })?.value { info = family }
            let label = String(text[whole]).trimmingCharacters(in: .whitespaces)
            if let info, seen.insert(code).inserted {
                findings.append(IngredientFinding(match: label, name: "\(code) \(info.name)", status: info.status, note: info.note))
            }
        }

        // Words, with longer phrases consuming their range first.
        var taken: [Range<String.Index>] = []
        let hits = wordMatcher.matches(in: text).sorted { a, b in
            text.distance(from: a.range.lowerBound, to: a.range.upperBound) > text.distance(from: b.range.lowerBound, to: b.range.upperBound)
        }
        for hit in hits {
            if taken.contains(where: { $0.overlaps(hit.range) }) { continue }
            taken.append(hit.range)
            let key = hit.term.replacingOccurrences(of: "[\\s\\-_]+", with: " ", options: .regularExpression)
            let info = wordLookup[key] ?? wordLookup[hit.term] ?? wordLookup[key.replacingOccurrences(of: " ", with: "-")]
            guard let info, seen.insert(info.name).inserted else { continue }
            findings.append(IngredientFinding(match: hit.term, name: info.name, status: info.status, note: info.note))
        }

        findings.sort { $0.status < $1.status }
        let overall: IngredientReport.Overall
        let summary: String
        if findings.contains(where: { $0.status == .haram }) {
            overall = .haram
            let names = findings.filter { $0.status == .haram }.map(\.name).joined(separator: ", ")
            summary = "Contains something haram: \(names)."
        } else if findings.contains(where: { $0.status == .doubtful }) {
            overall = .doubtful
            let names = findings.filter { $0.status == .doubtful }.map(\.name).joined(separator: ", ")
            summary = "Doubtful (mushbooh): \(names). The source decides; ask the maker or look for a halal mark."
        } else if findings.isEmpty {
            overall = .nothingRecognised
            summary = "Nothing on my list was found in that text. That doesn't make it halal; check the meat and any certificate."
        } else {
            overall = .noConcernsFound
            summary = "No haram or doubtful ingredients from my list were found. Meat or gelatine still needs a halal source."
        }
        return IngredientReport(overall: overall, findings: findings, summary: summary)
    }
}
