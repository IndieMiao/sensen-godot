// SEN-C-885: the dynamic farm parcel layers' payloads and state, the iOS twin of Android's ParcelPayload.kt,
// ParcelLayerState.kt, ParcelBuildingSelection.kt, ParcelBuildingHeights.kt and ParcelMiniaturePick.kt (same checks,
// colours, expressions and limits). Foundation only, so tools/ios/test_parcel_payload.sh runs it on the Mac without
// Mapbox; ParcelMapController.swift puts it on the map. Expressions and layers are JSON values ([Any], [String: Any])
// handed to Mapbox as they are. Not ported: C-716's scheme B city and its C-724 underlay and plates (city_url is checked
// and ignored, so the tilted map shows the grey 3D buildings, as Android without the city).
import Foundation

struct ParcelPayloadError: Error, Equatable {
    let code: String
}

@inline(__always) func parcelRequire(_ ok: Bool, _ code: String = "invalid") throws {
    if !ok { throw ParcelPayloadError(code: code) }
}

/// JSONSerialization's values: a Bool and a number are both NSNumber, told apart here.
enum ParcelJSON {
    static func parse(_ raw: String) throws -> Any {
        guard let data = raw.data(using: .utf8) else { throw ParcelPayloadError(code: "invalid_json") }
        do { return try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) } catch {
            throw ParcelPayloadError(code: "invalid_json")
        }
    }
    static func isBool(_ value: Any?) -> Bool {
        guard let n = value as? NSNumber else { return false }
        return CFGetTypeID(n) == CFBooleanGetTypeID()
    }
    static func bool(_ value: Any?) -> Bool? { isBool(value) ? (value as! NSNumber).boolValue : nil }
    static func number(_ value: Any?) -> Double? {
        guard let n = value as? NSNumber, !isBool(n) else { return nil }
        return n.doubleValue
    }
    static func string(_ value: Any?) -> String? { value as? String }
    static func stringify(_ value: Any) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .withoutEscapingSlashes]),
              let text = String(data: data, encoding: .utf8) else { return "null" }
        return text
    }
}

struct ParcelSourceConfig: Equatable {
    var parcelUrl: String
    var buildingsUrl: String
    var minZoom: Double
    var addressMinZoom: Double
    var sourceType = "geojson"
    var tiles: [String] = []
    var sourceLayer: String?
    var sourceMinZoom = 0
    var sourceMaxZoom = 22
    var buildingSource = "datasf"
    var mapboxBuildingLayers = ["building"]
    /// C-124: set by the player's Retry or the building load timeout; a building copy still loading is fetched again.
    var refetchBuildings = false
    /// C-716: checked as on Android, not drawn on iOS.
    var cityUrl = ""
}

/// C-130: the dynamic farm starter zone marker: the zone's boundary ring ([lng, lat], closed) and style.
struct StarterZoneMarker: Equatable {
    let ring: [(Double, Double)]
    let lineColor: String
    let lineWidth: Double
    let maskColor: String
    let maskOpacity: Double
    static func == (a: StarterZoneMarker, b: StarterZoneMarker) -> Bool {
        a.ring.elementsEqual(b.ring, by: { $0 == $1 }) && a.lineColor == b.lineColor && a.lineWidth == b.lineWidth
            && a.maskColor == b.maskColor && a.maskOpacity == b.maskOpacity
    }
}

/// C-314: one part of a parcel's miniature, already placed by Godot (parcel_miniatures.gd).
struct MiniaturePart: Equatable {
    let model: String
    let lng: Double
    let lat: Double
    let yaw: Double
    let scale: [Double]
    let lift: Double
}

struct ParcelMiniature: Equatable {
    let id: String
    let parts: [MiniaturePart]
}

/// [candidate] (C-311): one of the houses a player without a home is offered (C-286 config.json first_home), still free.
struct ParcelVisualState: Equatable {
    var selected = false
    var claimed = false
    var own = false
    var candidate = false
    var empty: Bool { !selected && !claimed && !own && !candidate }
}

/// Parcel states in the order they first came, as Android's linked map (the expressions list them in that order).
typealias ParcelStates = [(id: String, state: ParcelVisualState)]

struct ParcelTicket: Equatable {
    let generation: Int64
    let epoch: Int64
    let serial: Int64
}

/// Main-thread state only, as ParcelLayerState.kt.
final class ParcelLayerState {
    private(set) var generation: Int64 = -1
    private(set) var epoch: Int64 = 0
    private(set) var active = false
    private(set) var ready = false
    private var querySerial: Int64 = 0
    private var interactive = true
    private var order: [String] = []
    private var states: [String: ParcelVisualState] = [:]

    func begin(_ next: Int64) -> Int64? {
        if next < 0 || next < generation { return nil }
        if next != generation { states.removeAll(); order.removeAll() }
        generation = next; active = true; ready = false; epoch += 1; querySerial += 1
        return epoch
    }
    @discardableResult func reloading() -> Int64 { ready = false; epoch += 1; querySerial += 1; return epoch }
    func accepts(_ turn: Int64) -> Bool { active && turn == epoch }
    func loaded(_ turn: Int64) -> Bool {
        if !accepts(turn) { return false }
        ready = true
        return true
    }
    func update(_ next: Int64, _ batch: ParcelStates) throws -> ParcelStates {
        if !active || generation != next { return [] }
        var retained = Set(states.keys)
        for (id, visual) in batch { if visual.empty { retained.remove(id) } else { retained.insert(id) } }
        try parcelRequire(retained.count <= 3000, "state_limit")
        var changed: ParcelStates = []
        for (id, state) in batch {
            let previous = states[id] ?? ParcelVisualState()
            if previous == state { continue }
            if state.empty {
                states.removeValue(forKey: id); order.removeAll { $0 == id }
            } else {
                if states[id] == nil { order.append(id) }
                states[id] = state
            }
            changed.append((id, state))
        }
        return changed
    }
    func replay() -> ParcelStates { order.compactMap { id in states[id].map { (id, $0) } } }
    func unavailable() { ready = false; querySerial += 1 }
    func invalidateQueries() { querySerial += 1 }
    func setInteractive(_ value: Bool) {
        if interactive == value { return }
        interactive = value; querySerial += 1
    }
    func query(_ next: Int64) -> ParcelTicket? {
        if !active || !ready || !interactive || next != generation { return nil }
        querySerial += 1
        return ParcelTicket(generation: generation, epoch: epoch, serial: querySerial)
    }
    func current(_ ticket: ParcelTicket) -> Bool {
        active && ready && interactive && ticket.generation == generation && ticket.epoch == epoch && ticket.serial == querySerial
    }
    func clear(_ next: Int64) -> Bool {
        if next != generation { return false }
        active = false; ready = false; epoch += 1; querySerial += 1; states.removeAll(); order.removeAll()
        return true
    }
}

/// C-118/C-124: the DataSF building GeoJSON is one source kept per style and URL; each added copy has its own id.
final class ParcelBuildingsSource {
    enum Plan { case reuse, add, replace }
    private let prefix: String
    private(set) var id: String?
    private(set) var url: String?
    private(set) var loaded = false
    private var failed = false
    private var copies = 0

    init(prefix: String) { self.prefix = prefix }
    func plan(_ next: String, exists: Bool, refetch: Bool = false) -> Plan {
        if id == nil || !exists { return .add }
        if next != url || failed || (refetch && !loaded) { return .replace }
        return .reuse
    }
    func added(_ next: String) -> String {
        url = next; loaded = false; failed = false
        copies += 1
        let made = "\(prefix)-\(copies)"
        id = made
        return made
    }
    func markLoaded(_ source: String) -> Bool {
        if source != id || failed || loaded { return false }
        loaded = true
        return true
    }
    func markFailed(_ source: String?) -> Bool {
        guard let source, source == id else { return false }
        loaded = false; failed = true
        return true
    }
    func stale(_ source: String?) -> Bool {
        guard let source else { return false }
        return source != id && source.hasPrefix("\(prefix)-")
    }
    func dropped() { id = nil; url = nil; loaded = false; failed = false }
}

/// C-27: the one tap waiting for map idle; newer taps replace older ones.
final class ParcelIdleWait<T: AnyObject> {
    private(set) var pending: T?
    func park(_ value: T) { pending = value }
    func resume(_ ready: Bool) -> T? {
        guard ready else { return nil }
        defer { pending = nil }
        return pending
    }
    func expire(_ value: T) -> Bool {
        let mine = pending === value
        if mine { pending = nil }
        return mine
    }
    func drop() { pending = nil }
}

/// C-83: a tap needs only the sources it queries loaded for the current camera and one frame rendered with them.
final class ParcelQuerySettle {
    private var required: Set<String> = []
    private var loaded: Set<String> = []
    private var frameDue = false
    private(set) var settled = false
    func reset(_ sources: Set<String>) { required = sources; unsettle() }
    func cameraChanged() { unsettle() }
    func tileLoaded(_ source: String, _ complete: Bool?) {
        guard required.contains(source), let complete else { return }
        if !complete { loaded.remove(source); frameDue = false; settled = false; return }
        if loaded.insert(source).inserted && !settled && loaded.isSuperset(of: required) { frameDue = true }
    }
    /// True when this frame is the first rendered with every required source loaded.
    func frameRendered() -> Bool {
        if !frameDue { return false }
        frameDue = false; settled = true
        return true
    }
    private func unsettle() { loaded.removeAll(); frameDue = false; settled = false }
    static func sourcesFor(_ parcels: String, datasf: Bool, buildings: String?) -> Set<String> {
        if !datasf { return [parcels, "composite"] }
        guard let buildings else { return [] }
        return [parcels, buildings]
    }
}

/// C-130 (V-362): the parcel source's load timeout counts only while the source is awaited and drawn.
final class ParcelSourceTimeout {
    private var token: Int64 = 0
    private(set) var armed = false
    func update(awaited: Bool, drawn: Bool) -> Int64? {
        if !awaited || !drawn { if armed { reset() }; return nil }
        if armed { return nil }
        armed = true
        token += 1
        return token
    }
    func reset() { armed = false; token += 1 }
    func fires(_ token: Int64) -> Bool { armed && token == self.token }
}

/// A single volatile native geometry. The key reveals no provider identifier or coordinates.
final class ParcelBuildingSelection<Geometry> {
    private let newKey: () -> String
    private var key = ""
    private var geometry: Geometry?
    private var generation: Int64 = -1
    private var epoch: Int64 = -1
    init(newKey: @escaping () -> String = { UUID().uuidString.lowercased() }) { self.newKey = newKey }
    func remember(_ ticket: ParcelTicket, _ value: Geometry) -> String {
        clear(); generation = ticket.generation; epoch = ticket.epoch; geometry = value; key = newKey()
        return key
    }
    func lookup(_ nextGeneration: Int64, _ nextEpoch: Int64, _ candidate: String) -> Geometry? {
        !candidate.isEmpty && candidate == key && nextGeneration == generation && nextEpoch == epoch ? geometry : nil
    }
    func clear() { key = ""; geometry = nil; generation = -1; epoch = -1 }
}

enum ParcelPayload {
    static let emptyCollection: [String: Any] = ["type": "FeatureCollection", "features": [Any]()]
    static let propertyKeys: Set<String> = ["block_id", "parcel_id", "selection_unit", "name", "address", "address_count",
        "center", "center_lon", "center_lat", "bbox", "cell_count", "core_cell_count", "extension_cell_count",
        "total_cell_count", "farm_path", "source_area_m2", "inset_area_m2", "building_count"]
    private static let idPattern = try! NSRegularExpression(pattern: "^p-[A-Za-z0-9._:*-]{1,126}$")
    private static let layerPattern = try! NSRegularExpression(pattern: "^[A-Za-z0-9_-]{1,64}$")
    private static let buildingLayerPattern = try! NSRegularExpression(pattern: "^[A-Za-z0-9_-]{1,80}$")
    private static let colorPattern = try! NSRegularExpression(pattern: "^#[0-9A-Fa-f]{6}$")

    static func matches(_ pattern: NSRegularExpression, _ text: String) -> Bool {
        pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }
    static func validId(_ id: String) -> Bool { matches(idPattern, id) }

    /// C-716's city cache bounds (CityPayload.kt), so a config Android takes is taken here too.
    static let cityCacheRange = 16...4096

    static func config(_ raw: String) throws -> ParcelSourceConfig {
        try parcelRequire(raw.utf16.count <= 16384)
        guard let input = try ParcelJSON.parse(raw) as? [String: Any] else { throw ParcelPayloadError(code: "invalid") }
        try parcelRequire(ParcelJSON.string(input["promote_id"]) == "block_id", "promote_id_must_be_block_id")
        func url(_ text: String, template: Bool = false) throws -> String {
            var parsed = text
            if template {
                for key in ["{z}", "{x}", "{y}"] {
                    try parcelRequire(parsed.components(separatedBy: key).count == 2, "xyz_template_required")
                    parsed = parsed.replacingOccurrences(of: key, with: "0")
                }
            }
            let parts = URLComponents(string: parsed)
            try parcelRequire(parts?.scheme == "https" && !(parts?.host ?? "").trimmingCharacters(in: .whitespaces).isEmpty
                && parts?.user == nil && parts?.password == nil && parts?.fragment == nil, "https_source_required")
            return text
        }
        func optionalString(_ key: String) throws -> String? {
            guard let value = input[key], !(value is NSNull) else { return nil }
            guard let text = value as? String else { throw ParcelPayloadError(code: "invalid") }
            return text
        }
        let type = try optionalString("source_type") ?? "geojson"
        let building = try optionalString("building_source") ?? "datasf"
        try parcelRequire(["geojson", "vector"].contains(type) && ["mapbox", "datasf"].contains(building))
        let parcelUrl = try optionalString("parcel_url") ?? ""
        var tiles: [String] = []
        if let list = input["parcel_tiles"], !(list is NSNull) {
            guard let items = list as? [Any] else { throw ParcelPayloadError(code: "invalid") }
            tiles = try items.map { item in
                guard let text = item as? String else { throw ParcelPayloadError(code: "invalid") }
                return try url(text, template: true)
            }
        }
        try parcelRequire(tiles.count <= 4)
        let layer = try optionalString("parcel_source_layer")
        func int(_ key: String, _ fallback: Int) throws -> Int {
            guard let value = input[key] else { return fallback }
            guard let n = ParcelJSON.number(value), n.isFinite, abs(n) < 1e9 else { throw ParcelPayloadError(code: "invalid") }
            return Int(n)
        }
        let sourceMin = type == "vector" ? try int("source_minzoom", 15) : 0
        let sourceMax = type == "vector" ? try int("source_maxzoom", 18) : 22
        if type == "vector" {
            try parcelRequire(parcelUrl.isEmpty != tiles.isEmpty, "one_tile_locator_required")
            try parcelRequire(layer.map { matches(layerPattern, $0) } ?? false, "source_layer_required")
            try parcelRequire(sourceMin >= 0 && sourceMin <= sourceMax && sourceMax <= 22)
        } else {
            try parcelRequire(!parcelUrl.isEmpty && tiles.isEmpty)
        }
        if !parcelUrl.isEmpty { _ = try url(parcelUrl) }
        let buildingsUrl = try optionalString("buildings_url") ?? ""
        if building == "datasf" { _ = try url(buildingsUrl) }
        var layers = ["building"]
        if let list = input["mapbox_building_layers"], !(list is NSNull) {
            guard let items = list as? [Any] else { throw ParcelPayloadError(code: "invalid") }
            layers = try items.map { item in
                guard let text = item as? String else { throw ParcelPayloadError(code: "invalid") }
                return text
            }
        }
        try parcelRequire((1...8).contains(layers.count) && Set(layers).count == layers.count
            && layers.allSatisfy { matches(buildingLayerPattern, $0) })
        guard let min = ParcelJSON.number(input["min_zoom"]), let address = ParcelJSON.number(input["address_min_zoom"]) else {
            throw ParcelPayloadError(code: "invalid")
        }
        try parcelRequire(min.isFinite && address.isFinite && (0.0...22.0).contains(min) && address >= min && address <= 22.0)
        var refetch = false
        if let value = input["refetch_buildings"] {
            guard let flag = ParcelJSON.bool(value) else { throw ParcelPayloadError(code: "invalid") }
            refetch = flag
        }
        // C-716: checked as on Android (the city needs the DataSF buildings), not drawn here.
        var city = ""
        if let value = input["city_url"], !(value is NSNull) {
            guard let text = value as? String else { throw ParcelPayloadError(code: "invalid") }
            city = text
        }
        if !city.isEmpty {
            _ = try url(city)
            try parcelRequire(city.hasSuffix("/") && !city.contains("?") && building == "datasf", "city_url_invalid")
        }
        if let value = input["city_cache_mb"] {
            guard let mb = ParcelJSON.number(value) else { throw ParcelPayloadError(code: "invalid") }
            try parcelRequire(mb.isFinite && cityCacheRange.contains(Int(mb)), "city_cache_mb_out_of_range")
        }
        if let value = input["city_local"] { try parcelRequire(ParcelJSON.isBool(value)) }
        return ParcelSourceConfig(parcelUrl: parcelUrl, buildingsUrl: buildingsUrl, minZoom: min, addressMinZoom: address,
                                  sourceType: type, tiles: tiles, sourceLayer: layer, sourceMinZoom: sourceMin,
                                  sourceMaxZoom: sourceMax, buildingSource: building, mapboxBuildingLayers: layers,
                                  refetchBuildings: refetch, cityUrl: city)
    }

    static func states(_ raw: String) throws -> ParcelStates {
        try parcelRequire(raw.utf16.count <= 1024 * 1024)
        guard let batch = try ParcelJSON.parse(raw) as? [Any] else { throw ParcelPayloadError(code: "invalid") }
        try parcelRequire(batch.count <= 3000)
        var result: ParcelStates = []
        var seen = Set<String>()
        for entry in batch {
            guard let item = entry as? [String: Any] else { throw ParcelPayloadError(code: "invalid") }
            guard let id = item["block_id"] as? String else { throw ParcelPayloadError(code: "block_id_required") }
            try parcelRequire(validId(id) && seen.insert(id).inserted)
            func bit(_ name: String) throws -> Bool {
                guard let value = ParcelJSON.bool(item[name]) else { throw ParcelPayloadError(code: "state_field_missing") }
                return value
            }
            // C-311: "candidate" is optional (false when absent), so a batch without it keeps its meaning.
            var candidate = false
            if let value = item["candidate"] {
                guard let flag = ParcelJSON.bool(value) else { throw ParcelPayloadError(code: "invalid") }
                candidate = flag
            }
            result.append((id, ParcelVisualState(selected: try bit("selected"), claimed: try bit("claimed"), own: try bit("own"),
                                                 candidate: candidate)))
        }
        return result
    }

    /// Claimer names keyed by parcel. Nicknames stay plain strings: they become string literals, never expressions.
    static func claims(_ raw: String) throws -> [(id: String, nickname: String)] {
        try parcelRequire(raw.utf16.count <= 1024 * 1024)
        guard let input = try ParcelJSON.parse(raw) as? [Any] else { throw ParcelPayloadError(code: "invalid") }
        try parcelRequire(input.count <= 3000)
        var names: [(id: String, nickname: String)] = []
        var seen = Set<String>()
        for entry in input {
            guard let item = entry as? [String: Any], let id = item["block_id"] as? String,
                  let nickname = item["nickname"] as? String else { throw ParcelPayloadError(code: "invalid") }
            try parcelRequire(validId(id) && seen.insert(id).inserted)
            try parcelRequire((1...80).contains(nickname.utf16.count))
            names.append((id, nickname))
        }
        return names
    }
    /// text-field for the parcel source: each claimed block_id maps to its claimer's name, everything else to "".
    static func claimLabel(_ names: [(id: String, nickname: String)]) -> Any {
        if names.isEmpty { return "" }
        var out: [Any] = ["match", ["get", "block_id"]]
        for (id, nickname) in names { out.append(id); out.append(nickname) }
        out.append("")
        return out
    }
    /// Only claimed parcels are labelled; an empty filter list still parses as a valid expression.
    static func claimFilter(_ names: [(id: String, nickname: String)]) -> [Any] {
        ["in", ["get", "block_id"], ["literal", names.map { $0.id }]]
    }

    // C-112 (C-103#18): own green, someone else's red, deeper while selected; claimable yellow is the selection's highlight.
    static let ownColor = "#3E9B55"
    static let takenColor = "#D2493F"
    static let claimableColor = "#FFD15C"
    static let ownOpacity = 0.55
    static let ownSelectedOpacity = 0.75
    static let takenOpacity = 0.5
    static let takenSelectedOpacity = 0.7

    /// `["match", ["get","block_id"], [ids…], value, …, fallback]`; with no group a never-matching "" keeps it valid and
    /// feature-dependent, so the layer stays hit-tested when nothing is owned.
    static func byParcel(_ groups: [([String], Any)], _ fallback: Any) -> [Any] {
        var out: [Any] = ["match", ["get", "block_id"]]
        let used = groups.filter { !$0.0.isEmpty }
        if used.isEmpty { out.append(""); out.append(fallback) }
        for (ids, value) in used { out.append(ids); out.append(value) }
        out.append(fallback)
        return out
    }
    private static func ids(_ states: ParcelStates, _ test: (ParcelVisualState) -> Bool) -> [String] {
        states.filter { test($0.state) }.map { $0.id }
    }
    /// fill-color of the DataSF building layer.
    static func buildingColor(_ states: ParcelStates) -> [Any] { byParcel([(ids(states) { $0.own }, ownColor)], takenColor) }
    /// fill-opacity of the DataSF building layer: 0 for every building whose parcel is neither own nor someone else's.
    static func buildingOpacity(_ states: ParcelStates) -> [Any] {
        byParcel([
            (ids(states) { $0.own && !$0.selected }, ownOpacity), (ids(states) { $0.own && $0.selected }, ownSelectedOpacity),
            (ids(states) { $0.claimed && !$0.own && !$0.selected }, takenOpacity),
            (ids(states) { $0.claimed && !$0.own && $0.selected }, takenSelectedOpacity),
        ], 0.0)
    }

    // C-311: the DataSF buildings standing up in 3D once the player tilts the map.
    static let selectedRaiseM = 8.0
    static let defaultHeightM = 9.0
    static let candidateColor = "#E9B43C"
    static let extrusionMinPitch = 1.0
    static let extrusionFullPitch = 10.0
    /// `#rrggbb` of [color] at [opacity] over [under] (both `#rrggbb`).
    static func over(_ color: String, _ opacity: Double, _ under: String) -> String {
        func rgb(_ hex: String) -> [Int] {
            let chars = Array(hex)
            return [1, 3, 5].map { Int(String(chars[$0..<$0 + 2]), radix: 16) ?? 0 }
        }
        let top = rgb(color), bottom = rgb(under)
        return "#" + (0..<3).map { String(format: "%02X", Int((Double(top[$0]) * opacity + Double(bottom[$0]) * (1 - opacity)).rounded())) }
            .joined()
    }
    /// Streets v12's building paint, hsl(20, 15%, 85%).
    static let building3dColor = "#DED7D3"
    private static func extrusionGroups(_ states: ParcelStates, _ claimable: String) -> [([String], String)] {
        let picked = validId(claimable) ? claimable : ""
        var groups: [String: [String]] = ["claimable": [], "own_selected": [], "own": [], "taken_selected": [], "taken": [], "candidate": []]
        let order = ["claimable", "own_selected", "own", "taken_selected", "taken", "candidate"]
        if !picked.isEmpty { groups["claimable"]!.append(picked) }
        for (id, s) in states where id != picked {
            let group: String?
            if s.own { group = s.selected ? "own_selected" : "own" }
            else if s.claimed { group = s.selected ? "taken_selected" : "taken" }
            else if s.candidate { group = "candidate" }
            else { group = nil }
            if let group { groups[group]!.append(id) }
        }
        let base = building3dColor
        let colors = ["claimable": over(claimableColor, 0.65, base), "own_selected": over(ownColor, ownSelectedOpacity, base),
                      "own": over(ownColor, ownOpacity, base), "taken_selected": over(takenColor, takenSelectedOpacity, base),
                      "taken": over(takenColor, takenOpacity, base), "candidate": candidateColor]
        return order.map { (groups[$0]!, colors[$0]!) }
    }
    static func extrusionColor(_ states: ParcelStates, _ claimable: String) -> [Any] {
        byParcel(extrusionGroups(states, claimable).map { ($0.0, $0.1 as Any) }, building3dColor)
    }
    /// The parcels standing taller: the selected one (claimable, own or someone else's).
    static func raised(_ states: ParcelStates, _ claimable: String) -> [String] {
        var out = states.filter { $0.state.selected && ($0.state.own || $0.state.claimed) }.map { $0.id }
        if validId(claimable) && !out.contains(claimable) { out.append(claimable) }
        return out
    }
    /// fill-extrusion-height: the parcel's matched Mapbox height or 9 m, raised while selected; one branch per height.
    static func extrusionHeight(_ states: ParcelStates, _ claimable: String, _ heights: [String: Double] = [:]) -> [Any] {
        var byHeight: [Double: [String]] = [:]
        for (id, metres) in heights where validId(id) && metres.isFinite && metres > 0 { byHeight[metres, default: []].append(id) }
        let height = byParcel(byHeight.keys.sorted().map { (byHeight[$0]!.sorted(), $0 as Any) }, defaultHeightM)
        return ["+", height, byParcel([(raised(states, claimable), selectedRaiseM)], 0.0)]
    }
    /// fill-extrusion-opacity for a camera pitch: 0 while flat, fading in to 1 by 10°, in steps of 0.1.
    static func extrusionOpacity(_ pitch: Double) -> Double {
        if !pitch.isFinite || pitch < extrusionMinPitch { return 0 }
        let t = (pitch - extrusionMinPitch) / (extrusionFullPitch - extrusionMinPitch)
        return max((min(max(t, 0), 1) * 10).rounded() / 10, 0.1)
    }
    /// The 3D lights while the buildings stand (no shadows: SEN-C-200 F); flat ground lit exactly 1 (V-1129).
    static let ambientIntensity = 0.5
    static let sunPolarDeg = 40.0
    static let sunAzimuthDeg = 210.0
    static let sunIntensity = 0.6528
    /// V-1133/V-1134: read the building heights again once the camera has moved half the shorter side or half a level.
    static func heightsMoved(_ dx: Double, _ dy: Double, _ width: Double, _ height: Double, _ dZoom: Double) -> Bool {
        if !dx.isFinite || !dy.isFinite || !dZoom.isFinite { return true }
        return hypot(dx, dy) > 0.5 * min(width, height) || abs(dZoom) >= 0.5
    }
    /// C-311 (C-311#31 第 3 条): tilted, under the base map's first text label above its buildings.
    static func firstBaseLabel(_ layers: [(String, String)], _ hasText: (String) -> Bool) -> String? {
        labelAfter(layers, layers.firstIndex { $0.0 == "building" } ?? -1, hasText)
    }
    /// C-355: tilted, the miniatures go over the house and block numbers, still under the road and place names.
    static func labelOverNumbers(_ layers: [(String, String)], _ isNumber: (String) -> Bool, _ hasText: (String) -> Bool) -> String? {
        let building = layers.firstIndex { $0.0 == "building" } ?? -1
        let number = layers.lastIndex { $0.1 == "symbol" && isNumber($0.0) } ?? -1
        return labelAfter(layers, max(building, number), hasText)
    }
    static let numberLabels: Set<String> = ["building-number-label", "block-number-label", "housenum-label"]
    static func numberLabel(_ id: String, _ textField: String?) -> Bool { numberLabels.contains(id) || textField?.contains("house_num") == true }
    private static func labelAfter(_ layers: [(String, String)], _ after: Int, _ hasText: (String) -> Bool) -> String? {
        for (i, layer) in layers.enumerated() where i > after && layer.1 == "symbol" && !layer.0.hasPrefix("gensen-") && hasText(layer.0) {
            return layer.0
        }
        return nil
    }

    // C-314: the claimed parcels' miniatures, put together in Godot (parcel_miniatures.gd), one Mapbox model layer.
    /// The C-313 parts, packaged in the app as `gensen_mini_<name>.glb` by inject_map_underlay.py.
    static let miniatureModels = ["base_1", "base_2", "base_3", "cottage", "coop", "barn", "sheep_pen"]
    static func miniatureAsset(_ name: String) -> String { "gensen_mini_\(name).glb" }
    static func miniatureModelId(_ name: String) -> String { "gensen-mini-\(name)" }
    static let maxMiniatureParts = 4000
    /// C-850: the bases are sent (one's own base's tap, Q-587) but not drawn.
    static let undrawnMiniatures: Set<String> = ["base_1", "base_2", "base_3"]
    /// `{"parcels":[{"block_id","parts":[[model, lng, lat, yaw, [sx, sy, sz], lift], …]}]}`; anything malformed refuses all.
    static func miniatures(_ raw: String) throws -> [ParcelMiniature] {
        try parcelRequire(raw.utf16.count <= 2 * 1024 * 1024)
        guard let input = try ParcelJSON.parse(raw) as? [String: Any], let list = input["parcels"] as? [Any] else {
            throw ParcelPayloadError(code: "invalid")
        }
        try parcelRequire(list.count <= 3000)
        var seen = Set<String>()
        var total = 0
        return try list.map { entry in
            guard let item = entry as? [String: Any], let id = item["block_id"] as? String, let parts = item["parts"] as? [Any] else {
                throw ParcelPayloadError(code: "invalid")
            }
            try parcelRequire(validId(id) && seen.insert(id).inserted)
            try parcelRequire((1...17).contains(parts.count))
            total += parts.count
            try parcelRequire(total <= maxMiniatureParts)
            return ParcelMiniature(id: id, parts: try parts.map { p in
                guard let part = p as? [Any], part.count == 6 else { throw ParcelPayloadError(code: "invalid") }
                func number(_ i: Int, _ range: ClosedRange<Double>) throws -> Double {
                    guard let n = ParcelJSON.number(part[i]), n.isFinite, range.contains(n) else { throw ParcelPayloadError(code: "invalid") }
                    return n
                }
                guard let model = part[0] as? String, miniatureModels.contains(model), let scale = part[4] as? [Any], scale.count == 3 else {
                    throw ParcelPayloadError(code: "invalid")
                }
                let sizes = try scale.map { s -> Double in
                    guard let n = ParcelJSON.number(s), n.isFinite, n > 0, n <= 100 else { throw ParcelPayloadError(code: "invalid") }
                    return n
                }
                return MiniaturePart(model: model, lng: try number(1, -180...180), lat: try number(2, -85...85),
                                     yaw: try number(3, -360...360), scale: sizes, lift: try number(5, 0...50))
            })
        }
    }
    /// The model layer's source: one point per drawn part, its model id and transform as properties the layer reads.
    static func miniatureGeoJson(_ list: [ParcelMiniature]) -> [String: Any] {
        var features: [Any] = []
        for parcel in list {
            for part in parcel.parts where !undrawnMiniatures.contains(part.model) {
                features.append([
                    "type": "Feature",
                    "properties": ["block_id": parcel.id, "model": miniatureModelId(part.model), "rotation": [0.0, 0.0, part.yaw],
                                   "scale": part.scale, "translation": [0.0, 0.0, part.lift]] as [String: Any],
                    "geometry": ["type": "Point", "coordinates": [part.lng, part.lat]] as [String: Any],
                ] as [String: Any])
            }
        }
        return ["type": "FeatureCollection", "features": features]
    }
    /// The model layer: each point's own model and transform. No shadows (SEN-C-200 F), lit like the 3D buildings.
    static func miniatureLayer(_ id: String, _ source: String, _ minZoom: Double) -> [String: Any] {
        ["id": id, "type": "model", "source": source, "minzoom": minZoom,
         "layout": ["visibility": "none", "model-id": ["get", "model"]] as [String: Any],
         "paint": ["model-type": "common-3d", "model-rotation": ["array", "number", 3, ["get", "rotation"]] as [Any],
                   "model-scale": ["array", "number", 3, ["get", "scale"]] as [Any],
                   "model-translation": ["array", "number", 3, ["get", "translation"]] as [Any], "model-opacity": 1,
                   "model-cast-shadows": false, "model-receive-shadows": false] as [String: Any]]
    }
    /// filter of the 3D building layer: a parcel shown as a miniature has no 3D building of its own.
    static func withoutMiniatures(_ ids: [String]) -> [Any] {
        ["!", ["in", ["get", "block_id"], ["literal", ids.filter { validId($0) }]] as [Any]]
    }

    /// C-130 (C-129#6): Mapbox's buildings lighter under the DataSF buildings at the parcel zooms.
    static let mapboxBuildingUnderDatasf = 0.3
    static let buildingBaseColor = "hsl(20, 15%, 85%)"
    static let buildingBaseOutline = "hsl(20, 10%, 79%)"
    static func mapboxBuildingOpacity(_ minZoom: Double) -> [Any] {
        ["interpolate", ["linear"], ["zoom"], 15, 0, max(15.5, minZoom), mapboxBuildingUnderDatasf]
    }

    /// C-130 starter zone: "" clears the marker (nil); anything malformed fails, so a bad zone never half-draws.
    static func starterZone(_ raw: String) throws -> StarterZoneMarker? {
        if raw.isEmpty { return nil }
        try parcelRequire(raw.utf16.count <= 65536)
        guard let input = try ParcelJSON.parse(raw) as? [String: Any], let boundary = input["boundary"] as? [Any] else {
            throw ParcelPayloadError(code: "invalid")
        }
        let ring: [(Double, Double)] = try boundary.map { point in
            guard let pair = point as? [Any], pair.count == 2, let lng = ParcelJSON.number(pair[0]), let lat = ParcelJSON.number(pair[1]),
                  lng.isFinite, lat.isFinite, (-180.0...180.0).contains(lng), (-85.0...85.0).contains(lat) else {
                throw ParcelPayloadError(code: "invalid")
            }
            return (lng, lat)
        }
        try parcelRequire((4...512).contains(ring.count) && ring.first! == ring.last!, "closed_ring_required")
        func color(_ key: String) throws -> String {
            guard let text = input[key] as? String, matches(colorPattern, text) else { throw ParcelPayloadError(code: "invalid") }
            return text
        }
        func number(_ key: String, _ range: ClosedRange<Double>) throws -> Double {
            guard let n = ParcelJSON.number(input[key]), n.isFinite, range.contains(n) else { throw ParcelPayloadError(code: "invalid") }
            return n
        }
        return StarterZoneMarker(ring: ring, lineColor: try color("line_color"), lineWidth: try number("line_width", 0.5...12),
                                 maskColor: try color("mask_color"), maskOpacity: try number("mask_opacity", 0...1))
    }
    /// Twice the signed area in degrees (positive = counter-clockwise with north up).
    static func signedArea(_ ring: [(Double, Double)]) -> Double {
        zip(ring, ring.dropFirst()).reduce(0) { $0 + $1.0.0 * $1.1.1 - $1.1.0 * $1.0.1 }
    }
    /// The zone's two features: "mask" washes everything outside the zone (a world polygon with the zone as its hole,
    /// wound opposite to the outer ring) and "edge" is the boundary line.
    static func starterZoneGeoJson(_ zone: StarterZoneMarker) -> [String: Any] {
        func ring(_ points: [(Double, Double)]) -> [Any] { points.map { [$0.0, $0.1] } }
        let world: [(Double, Double)] = [(-180, -85), (180, -85), (180, 85), (-180, 85), (-180, -85)] // Counter-clockwise.
        let hole = signedArea(zone.ring) > 0 ? Array(zone.ring.reversed()) : zone.ring // Clockwise.
        func feature(_ kind: String, _ type: String, _ coordinates: [Any]) -> [String: Any] {
            ["type": "Feature", "properties": ["kind": kind], "geometry": ["type": type, "coordinates": coordinates] as [String: Any]]
        }
        return ["type": "FeatureCollection",
                "features": [feature("mask", "Polygon", [ring(world), ring(hole)]), feature("edge", "LineString", ring(zone.ring))]]
    }
    /// DataSF highlight: every footprint of one parcel, since its farm core is all of them (C-43 V-199). "" matches none.
    static func buildingFilter(_ parcelId: String) -> [Any] { ["==", ["get", "block_id"], validId(parcelId) ? parcelId : ""] }
    /// C-860: parcel [id]'s public properties among the parcel source's loaded features, or nil if it is not among them.
    static func parcelProperties(_ id: String, _ features: [[String: Any]]) -> [String: Any]? {
        for properties in features {
            if let found = publicProperties(properties), found["block_id"] as? String == id { return found }
        }
        return nil
    }
    /// C-867: the farm a DataSF building feature belongs to (its block_id), or nil.
    static func buildingParcel(_ properties: [String: Any]?) -> String? {
        guard let id = properties?["block_id"] as? String, validId(id) else { return nil }
        return id
    }
    /// C-867: a building answers its own farm alone, from the fills under the finger or else from the parcel source; only
    /// when neither has it (or Mapbox's buildings, which belong to no farm) do the fills answer.
    static func groundParcels(_ fills: [(String, [String: Any])], _ building: String?, _ sourced: [String: Any]?) -> [(String, [String: Any])] {
        guard let building else { return fills }
        if let own = fills.first(where: { $0.0 == building }) { return [own] }
        if let sourced, sourced["block_id"] as? String == building { return [(building, sourced)] }
        return fills
    }
    /// Copy only our public selection metadata; never geometry, device identity or arbitrary properties.
    static func publicProperties(_ properties: [String: Any]) -> [String: Any]? {
        guard let id = properties["block_id"] as? String, validId(id) else { return nil }
        var out: [String: Any] = [:]
        for key in propertyKeys { if let value = properties[key] { out[key] = value } }
        if out["center"] == nil, let lon = ParcelJSON.number(properties["center_lon"]), let lat = ParcelJSON.number(properties["center_lat"]),
           lon.isFinite, lat.isFinite, (-180.0...180.0).contains(lon), (-90.0...90.0).contains(lat) {
            out["center"] = [lon, lat]
        }
        return out
    }
    /// A query's answer: no geometry, only the parcels' public properties and the volatile building key.
    static func answer(_ ids: [String], _ properties: [[String: Any]], kind: String, buildingSource: String, buildingKey: String,
                       error: String) -> String {
        ParcelJSON.stringify(["parcel_ids": ids, "properties": properties, "kind": kind, "building_key": buildingKey,
                              "building_source": buildingSource, "error": error] as [String: Any])
    }
}

/// C-311: each parcel's 3D buildings take the height of the Mapbox Streets building they stand on (ParcelBuildingHeights.kt).
final class ParcelBuildingHeights {
    /// One polygon's outer ring as lng, lat pairs (closing point optional), with its bounds.
    final class Shape {
        let ring: [Double]
        let minX: Double, minY: Double, maxX: Double, maxY: Double
        init?(_ ring: [Double]) {
            guard ring.count >= 6, ring.count % 2 == 0 else { return nil }
            self.ring = ring
            var a = Double.greatestFiniteMagnitude, b = Double.greatestFiniteMagnitude
            var c = -Double.greatestFiniteMagnitude, d = -Double.greatestFiniteMagnitude
            for i in stride(from: 0, to: ring.count, by: 2) {
                a = min(a, ring[i]); c = max(c, ring[i]); b = min(b, ring[i + 1]); d = max(d, ring[i + 1])
            }
            minX = a; minY = b; maxX = c; maxY = d
        }
        /// Vertex average without a repeated closing point.
        lazy var centre: (Double, Double) = {
            let closed = ring[0] == ring[ring.count - 2] && ring[1] == ring[ring.count - 1]
            let n = closed ? ring.count / 2 - 1 : ring.count / 2
            var x = 0.0, y = 0.0
            for i in 0..<n { x += ring[2 * i]; y += ring[2 * i + 1] }
            return (x / Double(n), y / Double(n))
        }()
        func contains(_ x: Double, _ y: Double) -> Bool {
            if x < minX || x > maxX || y < minY || y > maxY { return false }
            var inside = false
            let n = ring.count / 2
            var j = n - 1
            for i in 0..<n {
                let xi = ring[2 * i], yi = ring[2 * i + 1], xj = ring[2 * j], yj = ring[2 * j + 1]
                if (yi > y) != (yj > y) && x < (xj - xi) * (y - yi) / (yj - yi) + xi { inside.toggle() }
                j = i
            }
            return inside
        }
    }
    struct Building { let shape: Shape; let height: Double }
    struct Footprint { let parcel: String; let shape: Shape }

    private let limit: Int
    private(set) var source: String?
    private var heights: [String: Double] = [:]
    init(limit: Int = 3000) { self.limit = limit }
    var count: Int { heights.count }
    func height(_ parcel: String) -> Double? { heights[parcel] }
    func all() -> [String: Double] { heights }
    func reset(_ next: String?) { if next != source { source = next; heights.removeAll() } }

    /// Matches this view's buildings to its footprints; returns the parcels whose height is new or taller than before.
    @discardableResult func update(_ buildings: [Building], _ footprints: [Footprint]) -> [String: Double] {
        let usable = buildings.filter { $0.height.isFinite && $0.height > 0 }
        if usable.isEmpty || footprints.isEmpty { return [:] }
        var found: [String: Double] = [:]
        func take(_ parcel: String, _ height: Double) {
            let metres = max(height.rounded(), 1)
            if metres > (found[parcel] ?? 0) { found[parcel] = metres }
        }
        let byFootprint = Grid(footprints) { $0.shape }
        for b in usable {
            let (x, y) = b.shape.centre
            byFootprint.at(x, y) { f in if f.shape.contains(x, y) { take(f.parcel, b.height) } }
        }
        let byBuilding = Grid(usable) { $0.shape }
        for f in footprints {
            let (x, y) = f.shape.centre
            byBuilding.at(x, y) { b in if b.shape.contains(x, y) { take(f.parcel, b.height) } }
        }
        if heights.count + found.keys.filter({ heights[$0] == nil }).count > limit {
            heights = heights.filter { found[$0.key] != nil }
        }
        var changed: [String: Double] = [:]
        for (parcel, height) in found.sorted(by: { $0.key < $1.key }) {
            let known = heights[parcel]
            if let known, height <= known { continue }
            if known == nil && heights.count >= limit { continue }
            heights[parcel] = height; changed[parcel] = height
        }
        return changed
    }

    /// A coarse cell index (~100 m) over shape bounds.
    private final class Grid<T> {
        static var cellSize: Double { 0.001 }
        static var maxSpan: Int64 { 32 }
        private var cells: [Int64: [T]] = [:]
        init(_ items: [T], _ shape: (T) -> Shape) {
            for item in items {
                let s = shape(item)
                if Self.cell(s.maxX) - Self.cell(s.minX) > Self.maxSpan || Self.cell(s.maxY) - Self.cell(s.minY) > Self.maxSpan { continue }
                for cx in Self.cell(s.minX)...Self.cell(s.maxX) {
                    for cy in Self.cell(s.minY)...Self.cell(s.maxY) { cells[Self.key(cx, cy), default: []].append(item) }
                }
            }
        }
        func at(_ x: Double, _ y: Double, _ visit: (T) -> Void) { cells[Self.key(Self.cell(x), Self.cell(y))]?.forEach(visit) }
        private static func cell(_ v: Double) -> Int64 { Int64((v / cellSize).rounded(.down)) }
        private static func key(_ x: Int64, _ y: Int64) -> Int64 { (x << 32) ^ (y & 0xffffffff) }
    }
}

/// C-360: tilted, the line from the camera through the finger is tested against each shown miniature building's box first
/// (ParcelMiniaturePick.kt); Q-587: one's own bases count too.
enum ParcelMiniaturePick {
    /// The C-313 buildings' bounds in model units: half width (x), half depth (z), height (y).
    static let bounds: [String: [Double]] = [
        "cottage": [1.39, 1.40, 2.713], "coop": [3.49, 2.49, 2.657], "barn": [5.47, 2.96, 3.02], "sheep_pen": [2.985, 2.985, 2.56],
    ]
    static let bases: [String: [Double]] = ["base_1": [8, 8, 0.5], "base_2": [8, 8, 0.5], "base_3": [8, 8, 0.5]]
    private static let metresPerDegree = 6378137.0 * Double.pi / 180.0
    private static let eps = 1e-9

    struct Hit: Equatable {
        let id: String
        let part: MiniaturePart
        let along: Double
    }

    static func pick(_ list: [ParcelMiniature], groundLng: Double, groundLat: Double, cameraLng: Double, cameraLat: Double,
                     cameraAltitude: Double, own: Set<String> = []) -> Hit? {
        guard groundLng.isFinite, groundLat.isFinite, cameraLng.isFinite, cameraLat.isFinite, cameraAltitude > 0 else { return nil }
        let east = metresPerDegree * cos(groundLat * .pi / 180)
        let north = metresPerDegree
        let dx = (cameraLng - groundLng) * east
        let dy = (cameraLat - groundLat) * north
        let dz = cameraAltitude
        var best: Hit?
        for parcel in list {
            for part in parcel.parts {
                guard let box = bounds[part.model] ?? (own.contains(parcel.id) ? bases[part.model] : nil) else { continue }
                let bx = (part.lng - groundLng) * east
                let by = (part.lat - groundLat) * north
                guard let along = enter(dx, dy, dz, bx, by, part.yaw, box[0] * part.scale[0], box[1] * part.scale[1], part.lift,
                                        part.lift + box[2] * part.scale[2]) else { continue }
                if best == nil || along > best!.along { best = Hit(id: parcel.id, part: part, along: along) }
            }
        }
        return best
    }

    /// Where the segment from the ground point to the camera first meets the turned box, seen from the camera; nil on a miss.
    static func enter(_ dx: Double, _ dy: Double, _ dz: Double, _ bx: Double, _ by: Double, _ yaw: Double, _ halfX: Double,
                      _ halfZ: Double, _ bottom: Double, _ top: Double) -> Double? {
        let r = yaw * .pi / 180
        let ux = cos(r), uy = -sin(r) // model x on the ground
        let vx = -sin(r), vy = -cos(r) // model z on the ground
        var low = 0.0, high = 1.0
        func clip(_ k: Double, _ offset: Double, _ from: Double, _ to: Double) -> Bool {
            if abs(k) < eps { return offset + from <= eps && 0 <= offset + to + eps }
            let a = (from + offset) / k, b = (to + offset) / k
            low = max(low, min(a, b)); high = min(high, max(a, b))
            return low <= high
        }
        if !clip(dx * ux + dy * uy, bx * ux + by * uy, -halfX, halfX) { return nil }
        if !clip(dx * vx + dy * vy, bx * vx + by * vy, -halfZ, halfZ) { return nil }
        if !clip(dz, 0, bottom, top) { return nil }
        return high
    }

    /// The part's footprint on the ground as a closed [lng, lat] ring (the selection's volatile geometry).
    static func footprint(_ part: MiniaturePart) -> [(Double, Double)] {
        guard let box = bounds[part.model] ?? bases[part.model] else { return [] }
        let r = part.yaw * .pi / 180
        let east = metresPerDegree * cos(part.lat * .pi / 180)
        let corners: [(Double, Double)] = [(-1, -1), (1, -1), (1, 1), (-1, 1), (-1, -1)]
        return corners.map { i, j in
            let x = i * box[0] * part.scale[0], z = j * box[1] * part.scale[1]
            let e = x * cos(r) - z * sin(r)
            let n = -x * sin(r) - z * cos(r)
            return (part.lng + e / east, part.lat + n / metresPerDegree)
        }
    }
}
