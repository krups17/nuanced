import FaceScan

/// Plain names for computed colours: each colour takes the name of the nearest entry here (CIEDE2000).
///
/// The hexes are typical renderings of everyday fashion and paint names, set by eye; colour names have no
/// standard values, so another source would place some of them differently. No name here describes skin,
/// and none uses "dark" (the palette says "deep").
enum ColourNames {
    static let entries: [(name: String, lab: LabColor)] = table.map { entry in
        guard let lab = LabColor(hex: entry.hex) else { preconditionFailure("bad hex for \(entry.name)") }
        return (entry.name, lab)
    }

    /// The nearest name not in `used`; the nearest overall if every name is used.
    static func name(for color: LabColor, avoiding used: Set<String>) -> String {
        let ranked = entries
            .map { (name: $0.name, distance: deltaE2000(color, $0.lab)) }
            .sorted { $0.distance != $1.distance ? $0.distance < $1.distance : $0.name < $1.name }
        return ranked.first { !used.contains($0.name) }?.name ?? ranked[0].name
    }

    private static let table: [(name: String, hex: String)] = [
        // Whites, greys and blacks
        ("crisp white", "#F8F8F6"), ("soft white", "#F2EFE8"), ("ivory", "#F1E9D2"), ("cream", "#EFE1C2"),
        ("oatmeal", "#D8C8AC"), ("sand", "#C9B38E"), ("stone", "#B9B0A2"), ("light grey", "#C9CACC"),
        ("dove grey", "#ABA9A6"), ("silver grey", "#A9AEB5"), ("greige", "#A89F94"), ("taupe", "#8B7B6E"),
        ("mid grey", "#808285"), ("slate grey", "#6B7780"), ("charcoal", "#3D4247"), ("graphite", "#2F3236"),
        ("soft black", "#1F1E21"), ("jet black", "#0E0E10"),
        // Browns and earth tones
        ("camel", "#B98A57"), ("tan", "#C8A27A"), ("caramel", "#A8693A"), ("cognac", "#8E4A2B"),
        ("chestnut", "#7A3F2A"), ("cocoa", "#6A4B3E"), ("chocolate", "#4E3024"), ("espresso", "#35241D"),
        ("mocha", "#7B5E50"), ("rosewood", "#7E4A4D"), ("mauve taupe", "#9A7F80"), ("khaki", "#A39A6C"),
        ("olive", "#6F6A2E"), ("deep olive", "#4A4A24"), ("army green", "#4F5536"), ("moss green", "#6E7A3E"),
        ("cinnamon", "#A0522D"), ("terracotta", "#C0623F"), ("rust", "#A84624"), ("ochre", "#C08A2B"),
        // Reds
        ("true red", "#C8102E"), ("tomato red", "#E04A32"), ("cherry red", "#B0122E"), ("raspberry", "#B3245A"),
        ("brick red", "#A2402F"), ("burnt orange", "#C25A1C"), ("wine", "#722F3F"), ("burgundy", "#800020"),
        ("oxblood", "#5A1A1C"), ("cranberry", "#9B1B3F"), ("berry", "#8C1F4F"), ("mulberry", "#6B2449"),
        // Pinks, corals and peaches
        ("bubblegum pink", "#F59CC1"), ("hot pink", "#E2407F"), ("fuchsia", "#C71F7A"), ("rose pink", "#D9708E"),
        ("dusty rose", "#B9787E"), ("blush pink", "#E8B7B5"), ("ballet pink", "#F1C9D2"), ("icy pink", "#F3DDE6"),
        ("watermelon", "#E5566C"), ("coral pink", "#F08F84"), ("coral", "#EE6A55"), ("peach", "#F5B38E"),
        ("apricot", "#F0A06A"), ("mauve", "#A87C98"), ("deep rose", "#A84A63"), ("orange", "#F07A1F"),
        // Yellows
        ("lemon yellow", "#F2E34A"), ("soft lemon", "#DCD674"), ("butter yellow", "#F3E5A1"), ("sunflower yellow", "#F2C21B"),
        ("golden yellow", "#E4A92A"), ("mustard", "#C9A227"), ("chartreuse", "#B8C43A"), ("lime green", "#7CC242"),
        // Greens
        ("sage", "#9DAE8B"), ("mint", "#A8E0C5"), ("leaf green", "#4E9A3A"), ("kelly green", "#2E9E4F"),
        ("emerald", "#009B74"), ("forest green", "#24543A"), ("bottle green", "#0D4A3A"),
        // Teals and aquas
        ("teal", "#007C80"), ("deep teal", "#0F4C55"), ("turquoise", "#2DB8AE"), ("aqua", "#66CCD6"),
        ("duck egg blue", "#A9D3D0"), ("peacock blue", "#0B6E8A"),
        // Blues
        ("cobalt blue", "#1F4FB3"), ("royal blue", "#2F55D4"), ("sapphire", "#1B3F8F"), ("cornflower blue", "#6690E0"),
        ("periwinkle", "#8F9BE0"), ("powder blue", "#B3CDE3"), ("sky blue", "#86BEE6"), ("ice blue", "#D5E6F2"),
        ("denim blue", "#3E5F8A"), ("steel blue", "#4A7FAF"), ("navy", "#1F2A48"), ("midnight blue", "#191D3F"),
        ("indigo", "#2E2A70"),
        // Purples
        ("violet", "#7A4FC6"), ("amethyst", "#8E5FB5"), ("lavender", "#B6A3DB"), ("lilac", "#C7A6CF"),
        ("icy lilac", "#E3DAEE"), ("plum", "#6E2D5C"), ("aubergine", "#3E1E36"), ("grape", "#5C2A72"),
        ("orchid", "#B565A7"),
    ]
}
