import Foundation

/// Fills a Gear Locker item from a catalog model the diver picked.
///
/// Picking a model is an explicit choice, so it sets the kind, maker and
/// model. It only fills what the catalog knows: an unknown warranty leaves
/// the diver's choice alone, and the service schedule is only replaced
/// while it is empty or still the suggested default for the kind (never
/// a schedule the diver changed). Serial number, purchase date, notes and
/// service history are never touched. Tanks also get the model's working
/// pressure and water capacity.
public enum GearCatalogAutofill {
    /// `catalog` is where the item's earlier pick, if any, is looked up.
    public static func apply(_ model: GearCatalogItem, to item: GearLockerItem, catalog: GearCatalog = .bundled) -> GearLockerItem {
        var result = item
        let oldSuggestion = item.catalogItemID.flatMap(catalog.item(id:)).map(suggestedSchedule(for:)) ?? []
        let scheduleUntouched = item.maintenance.isEmpty
            || item.maintenance.map(\.title) == GearMaintenance.suggestedTasks(for: item.kind).map(\.title)
            || item.maintenance.map(\.title) == oldSuggestion.map(\.title)

        result.kind = model.kind
        result.manufacturer = model.manufacturer
        result.model = model.model
        result.catalogItemID = model.id
        if result.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || result.name == defaultName(for: item) {
            result.name = model.model
        }
        if model.kind == .tank {
            // Working pressure and size come with the model (Serge,
            // 2026-12-09); the diver can still change them after.
            if let bar = model.workingPressureBar { result.specs.workingPressureBar = bar }
            if let liters = model.waterCapacityLiters { result.specs.waterCapacityLiters = liters }
        }
        if model.kind == .suit, let type = SuitType(model.category) {
            result.specs.suitType = type
        }
        if let warranty = model.warranty {
            result.warranty = warranty
        }
        if scheduleUntouched {
            result.maintenance = suggestedSchedule(for: model)
        }
        return result
    }

    /// The schedule a new item of this model starts with: the maker's
    /// service task if the catalog has one, else the suggestion for its kind
    /// and sub-category (none for a bare backplate).
    public static func suggestedSchedule(for model: GearCatalogItem) -> [MaintenanceTask] {
        if let service = model.serviceTask { return [service] }
        return GearMaintenance.suggestedTasks(for: model.kind, category: model.category)
    }

    /// The name an earlier pick filled in, so picking again can replace it.
    private static func defaultName(for item: GearLockerItem) -> String? {
        guard item.catalogItemID != nil else { return nil }
        return item.model
    }
}
