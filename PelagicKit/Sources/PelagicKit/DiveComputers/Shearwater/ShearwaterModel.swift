import Foundation

/// The Shearwater computers this app can download from over Bluetooth LE.
/// Codes and names: see `ShearwaterFraming.swift` for the source.
///
/// Perdix 3 is left out on purpose: Shearwater says it won't support new
/// direct Bluetooth integrations on it and points apps to its account
/// connection instead (docs/dive-computer-support.md).
public enum ShearwaterModel {
    public static let vendor = "Shearwater"
    public static let serviceUUID = "FE25C237-0ECE-443C-B0AA-E02033E7029D"
    /// Carries both directions: we write commands, the computer notifies answers.
    public static let characteristicUUID = "27B7570B-359E-45A3-91BB-CF7E70049BD2"

    static let names: [UInt8: String] = [
        3: "Petrel 2", // the first Petrel shares the code but has no Bluetooth LE
        5: "Perdix", 6: "Perdix AI", 7: "NERD 2", 8: "Teric", 9: "Peregrine",
        10: "Petrel 3", 11: "Perdix 2", 12: "Tern", 13: "Peregrine TX",
    ]

    private static let advertisedNames = [
        "Petrel", "Petrel 3", "NERD", "NERD 2", "Perdix", "Perdix 2",
        "Teric", "Peregrine", "Peregrine TX", "Tern",
    ]

    /// The model for a Bluetooth name such as "Peregrine TX 1234ABCD", or nil
    /// when it isn't a computer we can download from.
    public static func matching(advertisedName: String) -> String? {
        let name = advertisedName.trimmingCharacters(in: .whitespaces).lowercased()
        guard !name.hasPrefix("perdix 3") else { return nil }
        return advertisedNames
            .filter { name.hasPrefix($0.lowercased()) }
            .max { $0.count < $1.count }
    }
}
