// SEN-C-885: the dynamic farm parcel layers on the iOS map, the twin of Android's ParcelMapController.kt: the parcel and
// DataSF building sources, the own / someone else's / claimable fills, the selection's highlight, the 3D buildings and the
// C-314 miniatures while tilted, the claimers' names, the starter zone and the taps (C-360 miniature pick, C-860/C-867
// building farms). Same layer ids, colours, readiness answers and error codes as Android, so selection_controller.gd reads
// both alike. MapUnderlay.swift creates it with the map and carries its answers to MapBridgeIOS. Not ported: C-716's
// scheme B city (CityBuildings.kt) and its C-724 underlay; the tilted map shows the grey 3D buildings, as Android without it.
import UIKit
import CoreLocation
@_spi(Experimental) import MapboxMaps

final class ParcelMapController {
    static let fill = "gensen-parcel-fill"
    static let buildingFill = "gensen-parcel-building-fill"
    static let buildingsSource = "gensen-buildings-datasf"
    static let highlightFill = "gensen-selected-building-fill"
    static let building3d = "gensen-parcel-building-3d"
    static let miniaturesLayer = "gensen-parcel-miniatures"
    static let miniatureSource = "gensen-parcel-miniature-parts"
    static let mapboxSource = "composite"
    static let addresses = "gensen-parcel-addresses"
    static let claimNames = "gensen-parcel-claim-names"
    static let buildingBase = "gensen-parcel-building-base"
    static let mapboxBuildings = "building"
    static let zoneSource = "gensen-starter-zone"
    static let zoneMask = "gensen-starter-zone-mask"
    static let zoneEdge = "gensen-starter-zone-edge"
    static let zoneLayers = [zoneMask, zoneEdge]
    static let layers = [fill, buildingBase, buildingFill, highlightFill, building3d, miniaturesLayer, addresses, claimNames]
    /// Never drawn, still hit-tested: a feature-dependent 0 (a constant 0 may drop the layer from Mapbox's hit index).
    private static let hitOnly: [Any] = ["case", ["boolean", ["feature-state", "selected"], false], 0.0, 0.0]
    static let placeIconLayers = ["poi-label", "transit-label", "airport-label", "natural-point-label"]
    /// A tap right after a pan waits this long for map idle before answering "loading".
    static let idleWait: TimeInterval = 4
    /// The parcel source not loaded this long while its layers are drawn (camera at or above the selectable zoom).
    static let sourceTimeoutDelay: TimeInterval = 20

    private final class WaitingQuery {
        let requestId: Int64, generation: Int64, x: Double, y: Double, ticket: ParcelTicket, revision: Int64
        init(_ requestId: Int64, _ generation: Int64, _ x: Double, _ y: Double, _ ticket: ParcelTicket, _ revision: Int64) {
            self.requestId = requestId; self.generation = generation; self.x = x; self.y = y; self.ticket = ticket; self.revision = revision
        }
    }

    private weak var view: MapView?
    private let ready: (Int64, Int64, String) -> Void
    private let result: (Int64, Int64, Int64, String) -> Void
    private let error: (Int64, Int64, String) -> Void
    private let state = ParcelLayerState()
    private var config: ParcelSourceConfig?
    private var claims: [(id: String, nickname: String)] = []
    private var sources: [String: String] = [:]
    private var loaded = Set<String>()
    private var query: Cancelable?
    private let waiting = ParcelIdleWait<WaitingQuery>()
    private let settle = ParcelQuerySettle()
    private let buildingSelection = ParcelBuildingSelection<Geometry>()
    private let buildingSource = ParcelBuildingsSource(prefix: ParcelMapController.buildingsSource)
    private var buildingSourceAddedAt: CFTimeInterval = 0
    private var cameraRevision: Int64 = 0
    private var mapIdle = false
    private var mapboxLoadFailed = false
    private var closed = false
    /// The style has loaded once (Android's map.style). Not map.isStyleLoaded: that also waits for every source, ours too,
    /// so it is false while a parcel or building source loads and for good once one fails.
    private var styleReady = false
    private var cancelables = Set<AnyCancelable>()
    /// Place icon layer → its visibility before we hid it.
    private var hiddenPlaces: [String: Any] = [:]
    /// Mapbox's building fill-opacity before the DataSF buildings went over it.
    private var fadedBuildings: Any?
    private var zone: StarterZoneMarker?
    private let sourceTimeout = ParcelSourceTimeout()
    private var claimable = ""
    private var extrusionOpacity = 0.0
    private var lightsOn = false
    /// The style's own lights (id, type, set properties), read before ours went on.
    private var styleLights: [(id: String, type: String, properties: [String: Any])]?
    private let heights = ParcelBuildingHeights()
    private var heightQuery: Cancelable?
    private var heightTurn: Int64 = 0
    private var heightsAt: CLLocationCoordinate2D?
    private var heightsZoom = 0.0
    private var heightsDirty = true
    private var miniatures: [ParcelMiniature] = []
    private var miniatureLayer = false
    private lazy var miniatureAssets: Bool = {
        let missing = ParcelPayload.miniatureModels.filter { miniatureUri($0) == nil }
        if !missing.isEmpty { NSLog("[MapUnderlay] DYNAMIC_MINIATURES assets missing: \(missing)") }
        return missing.isEmpty
    }()

    init(view: MapView, ready: @escaping (Int64, Int64, String) -> Void, result: @escaping (Int64, Int64, Int64, String) -> Void,
         error: @escaping (Int64, Int64, String) -> Void) {
        self.view = view
        self.ready = ready; self.result = result; self.error = error
        let map: MapboxMap = view.mapboxMap
        styleReady = map.isStyleLoaded
        map.onStyleLoaded.observe { [weak self] _ in self?.styleLoaded() }.store(in: &cancelables)
        map.onCameraChanged.observe { [weak self] _ in
            guard let self else { return }
            self.cameraRevision += 1; self.mapIdle = false; self.settle.cameraChanged()
            if !self.closed && self.state.active { self.watchSourceTimeout(); self.applyTilt() }
        }.store(in: &cancelables)
        map.onMapIdle.observe { [weak self] _ in
            guard let self, !self.closed else { return }
            self.mapIdle = true
            if self.state.active { self.emitReady() }
            self.resumeWaiting(); self.refreshHeights()
        }.store(in: &cancelables)
        // C-83: our own sources can be ready for this camera while map-wide idle still waits on unrelated requests.
        map.onRenderFrameFinished.observe { [weak self] _ in
            guard let self, !self.closed, self.settle.frameRendered() else { return }
            if self.state.active { self.emitReady() }
            self.resumeWaiting()
        }.store(in: &cancelables)
        map.onSourceDataLoaded.observe { [weak self] event in self?.sourceLoaded(event) }.store(in: &cancelables)
        map.onMapLoadingError.observe { [weak self] event in self?.loadingFailed(event) }.store(in: &cancelables)
    }

    private var map: MapboxMap? { view?.mapboxMap }
    /// The map once its style has loaded; nil before.
    private var style: MapboxMap? { styleReady ? map : nil }

    private func styleLoaded() {
        guard !closed else { return }
        styleReady = true
        if !state.active && !hiddenPlaces.isEmpty {
            // C-145: icons held hidden through clear() stay hidden in the new style too (its own layers, own values).
            hiddenPlaces.removeAll(); style.map(hidePlaceIcons)
        }
        guard state.active else { return }
        query?.cancel(); query = nil; waiting.drop(); hiddenPlaces.removeAll(); fadedBuildings = nil // A new style: its own icons and buildings.
        state.reloading(); mapIdle = false; mapboxLoadFailed = false; buildingSelection.clear(); sources.removeAll(); loaded.removeAll()
        buildingSource.dropped() // The new style has none of our sources.
        lightsOn = false; styleLights = nil; extrusionOpacity = 0; cancelHeights(); heights.reset(nil)
        settle.reset([])
        install()
    }

    private func sourceLoaded(_ event: SourceDataLoaded) {
        guard !closed else { return }
        let id = event.sourceId
        if event.type == .tile { settle.tileLoaded(id, event.loaded) }
        if id == "composite" && event.loaded == true { mapboxLoadFailed = false }
        if event.type == .tile && event.loaded == true && (id == Self.mapboxSource || id == sources["buildings"]) { heightsDirty = true }
        if event.loaded == true {
            if buildingSource.markLoaded(id) {
                buildingsLog("LOADED ms=\(Int((CACurrentMediaTime() - buildingSourceAddedAt) * 1000))")
            } else if buildingSource.stale(id) {
                buildingsLog("STALE LOADED")
            }
        }
        if state.active && sources.values.contains(id) && event.loaded == true {
            let changed = loaded.insert(id).inserted
            let becameReady = !state.ready && sources["parcels"].map(loaded.contains) == true && state.loaded(state.epoch)
            if changed || becameReady { emitReady() }
            resumeWaiting()
        }
    }

    private func loadingFailed(_ event: MapLoadingError) {
        guard !closed else { return }
        let id = event.sourceId
        if buildingSource.markFailed(id) { buildingsLog("FAILED") } else if buildingSource.stale(id) { buildingsLog("STALE FAILED") }
        if config?.buildingSource == "mapbox" && id == "composite" {
            mapboxLoadFailed = true
            if state.active { emitReady(); error(state.generation, state.epoch, "building_load_failed") }
        }
        if state.active, let id, let kind = sources.first(where: { $0.value == id })?.key {
            loaded.remove(id)
            if kind == "parcels" { state.unavailable() }
            emitReady(); error(state.generation, state.epoch, "\(kind)_source_load_failed")
        }
    }

    func setSources(_ generation: Int64, _ raw: String) {
        if closed || generation < state.generation { return }
        let next: ParcelSourceConfig
        do { next = try ParcelPayload.config(raw) } catch {
            self.error(generation, state.epoch, "invalid_source_config"); return
        }
        let oldGeneration = state.generation
        if state.begin(generation) == nil { return }
        if oldGeneration != generation { claims = []; miniatures = [] }
        query?.cancel(); query = nil; waiting.drop()
        removeLayers(); config = next; mapIdle = false; mapboxLoadFailed = false; settle.reset([])
        if !next.cityUrl.isEmpty { NSLog("[MapUnderlay] DYNAMIC_CITY not drawn on iOS; the grey buildings stay") }
        if oldGeneration != generation { zone = nil } // Godot sends the zone again for every new generation.
        install()
    }

    @discardableResult private func addSource(_ map: MapboxMap, _ id: String, _ properties: [String: Any]) -> Bool {
        do { try map.addSource(withId: id, properties: properties); return true } catch {
            NSLog("[MapUnderlay] DYNAMIC source \(id) refused: \(error)"); return false
        }
    }
    @discardableResult private func addLayer(_ map: MapboxMap, _ properties: [String: Any], _ position: LayerPosition? = nil) -> Bool {
        do { try map.addLayer(with: properties, layerPosition: position); return true } catch {
            NSLog("[MapUnderlay] DYNAMIC layer \(properties["id"] ?? "") refused: \(error)"); return false
        }
    }
    @discardableResult private func set(_ map: MapboxMap, _ layer: String, _ property: String, _ value: Any) -> Bool {
        do { try map.setLayerProperty(for: layer, property: property, value: value); return true } catch {
            NSLog("[MapUnderlay] DYNAMIC \(layer).\(property) refused: \(error)"); return false
        }
    }

    private func install() {
        guard let cfg = config, !closed, state.active, let map = style else { return }
        let turn = state.epoch
        removeLayers()
        let parcel = "gensen-parcels-\(state.generation)-\(turn)"
        let highlight = "\(parcel)-highlight"
        sources["parcels"] = parcel; sources["highlight"] = highlight
        if cfg.buildingSource != "datasf" { dropBuildings() }
        var parcelSource: [String: Any] = ["type": cfg.sourceType, "maxzoom": cfg.sourceMaxZoom]
        if cfg.sourceType == "vector" {
            parcelSource["minzoom"] = cfg.sourceMinZoom
            if !cfg.tiles.isEmpty { parcelSource["tiles"] = cfg.tiles } else { parcelSource["url"] = cfg.parcelUrl }
            parcelSource["promoteId"] = [cfg.sourceLayer!: "block_id"]
        } else {
            parcelSource["data"] = cfg.parcelUrl; parcelSource["tolerance"] = 0.1
            parcelSource["promoteId"] = "block_id"
        }
        func withSourceLayer(_ layer: [String: Any]) -> [String: Any] {
            var out = layer
            if cfg.sourceType == "vector" { out["source-layer"] = cfg.sourceLayer }
            return out
        }
        // C-112: the parcel layer is never drawn; queryAt still uses its feature index.
        var ok = addSource(map, parcel, parcelSource) && addSource(map, highlight, ["type": "geojson", "data": ParcelPayload.emptyCollection])
            && addLayer(map, withSourceLayer(["id": Self.fill, "type": "fill", "source": parcel, "minzoom": cfg.minZoom,
                                              "paint": ["fill-color": "#3B7757", "fill-opacity": Self.hitOnly] as [String: Any]]))
        // DataSF: the yellow highlight filters the building source to the chosen parcel's footprints (C-43 V-199).
        var highlightLayer: [String: Any] = ["id": Self.highlightFill, "type": "fill", "source": highlight,
                                             "paint": ["fill-color": ParcelPayload.claimableColor, "fill-opacity": 0.65] as [String: Any]]
        if ok && cfg.buildingSource == "datasf" {
            if let buildings = installBuildings(map, cfg.buildingsUrl, cfg.refetchBuildings) {
                sources["buildings"] = buildings
                // C-43 V-199: drawn from the selectable zoom; a source no layer draws never reports loaded.
                highlightLayer["source"] = buildings; highlightLayer["minzoom"] = cfg.minZoom
                highlightLayer["filter"] = ParcelPayload.buildingFilter("")
                let states = state.replay()
                ok = addLayer(map, ["id": Self.buildingFill, "type": "fill", "source": buildings, "minzoom": cfg.minZoom,
                                    "paint": ["fill-color": ParcelPayload.buildingColor(states),
                                              "fill-opacity": ParcelPayload.buildingOpacity(states)] as [String: Any]])
                    && installBuildingBase(map, buildings, cfg.minZoom)
            } else {
                ok = false
            }
        }
        // C-83: the sources a tap queries, by the current building copy's id (C-124).
        settle.reset(ParcelQuerySettle.sourcesFor(parcel, datasf: cfg.buildingSource == "datasf", buildings: sources["buildings"]))
        ok = ok && addLayer(map, highlightLayer)
        // C-311: above the flat fills, under our labels. A refused 3D layer leaves the flat map as it was: logged only.
        if ok, let buildings = sources["buildings"], !addLayer(map, extrusionLayer(buildings, cfg.minZoom)) {
            NSLog("[MapUnderlay] DYNAMIC_BUILDINGS_3D layer refused")
        }
        if ok { installMiniatures(map, cfg.minZoom) }
        ok = ok
            && addLayer(map, withSourceLayer(["id": Self.addresses, "type": "symbol", "source": parcel, "minzoom": cfg.addressMinZoom,
                                              "layout": ["text-field": ["coalesce", ["get", "address"], ""], "text-size": 11,
                                                         "text-max-width": 8, "text-allow-overlap": false] as [String: Any],
                                              "paint": ["text-color": "#37463B", "text-halo-color": "#FFFFFF", "text-halo-width": 1.2] as [String: Any]]))
            && addLayer(map, withSourceLayer(["id": Self.claimNames, "type": "symbol", "source": parcel, "minzoom": cfg.minZoom,
                                              "filter": ParcelPayload.claimFilter(claims),
                                              "layout": ["text-field": ParcelPayload.claimLabel(claims), "text-size": 13, "text-max-width": 8,
                                                         "text-allow-overlap": false] as [String: Any],
                                              "paint": ["text-color": "#7A2620", "text-halo-color": "#FFFFFF", "text-halo-width": 1.5] as [String: Any]]))
        if !ok {
            removeLayers(); state.unavailable()
            error(state.generation, turn, "layer_install_failed"); return
        }
        hidePlaceIcons(map)
        installZone()
        extrusionOpacity = 0; applyTilt()
        emitReady() // source_ready gates picking on parcel data; hidden building layers must not block z17 selection.
        sourceTimeout.reset(); watchSourceTimeout()
    }

    /// C-130 (V-362): the parcel source loads only where a layer draws it, so its timeout counts only at or above minZoom.
    private func watchSourceTimeout() {
        guard let cfg = config, !closed, let map else { return }
        let turn = state.epoch
        guard let token = sourceTimeout.update(awaited: state.active && !state.ready, drawn: map.cameraState.zoom >= cfg.minZoom) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.sourceTimeoutDelay) { [weak self] in
            guard let self, !self.closed, self.sourceTimeout.fires(token), self.state.accepts(turn), !self.state.ready else { return }
            self.error(self.state.generation, turn, "source_timeout")
        }
    }

    /// C-118: reuse the loaded or still-loading building source; fetch again only for a new URL, a failure or a new style.
    private func installBuildings(_ map: MapboxMap, _ url: String, _ refetch: Bool) -> String? {
        let current = buildingSource.id
        let plan = buildingSource.plan(url, exists: current.map(map.sourceExists(withId:)) == true, refetch: refetch)
        buildingsLog("\(plan) loaded=\(buildingSource.loaded) refetch=\(refetch)")
        switch plan {
        case .reuse:
            if buildingSource.loaded { loaded.insert(current!) }
            return current
        case .replace:
            try? map.removeSource(withId: current!) // Its layer went in removeLayers.
        case .add:
            break
        }
        let id = buildingSource.added(url); buildingSourceAddedAt = CACurrentMediaTime()
        return addSource(map, id, ["type": "geojson", "data": url]) ? id : nil
    }
    private func dropBuildings() {
        if let map, let id = buildingSource.id, map.sourceExists(withId: id) { try? map.removeSource(withId: id) }
        buildingSource.dropped()
    }
    private func buildingsLog(_ text: String) { NSLog("[MapUnderlay] DYNAMIC_BUILDINGS_SOURCE \(text)") }
    private func emitReady() {
        let parcels = sources["parcels"].map(loaded.contains) == true
        let buildings = sources["buildings"].map(loaded.contains) == true
        let query = settled() && !mapboxLoadFailed && buildingLayers()?.isEmpty == false
        ready(state.generation, state.epoch, ParcelJSON.stringify(["source_ready": state.ready, "parcel_source_ready": parcels,
                                                                     "buildings_source_ready": buildings, "building_query_ready": query]))
    }

    func setStates(_ generation: Int64, _ raw: String) {
        if closed || !state.active || generation != state.generation { return }
        let batch: ParcelStates
        do { batch = try ParcelPayload.states(raw) } catch { self.error(generation, state.epoch, "invalid_states"); return }
        let changed: ParcelStates
        do { changed = try state.update(generation, batch) } catch { self.error(generation, state.epoch, "state_limit"); return }
        if !changed.isEmpty { applyStates() }
    }
    /// Repaints the building fill from every parcel's state; install() paints the latest states itself.
    private func applyStates() {
        guard let map = style, map.layerExists(withId: Self.buildingFill) else { return }
        let states = state.replay()
        if !set(map, Self.buildingFill, "fill-color", ParcelPayload.buildingColor(states))
            || !set(map, Self.buildingFill, "fill-opacity", ParcelPayload.buildingOpacity(states)) {
            error(state.generation, state.epoch, "states_update_failed")
        }
        applyExtrusion()
    }
    /// C-311: the 3D layer, hidden until the map tilts; its colours and heights follow every state and the claimable pick.
    private func extrusionLayer(_ buildings: String, _ minZoom: Double) -> [String: Any] {
        let states = state.replay()
        return ["id": Self.building3d, "type": "fill-extrusion", "source": buildings, "minzoom": minZoom, "layout": ["visibility": "none"],
                "filter": ParcelPayload.withoutMiniatures([]),
                "paint": ["fill-extrusion-color": ParcelPayload.extrusionColor(states, claimable),
                          "fill-extrusion-height": ParcelPayload.extrusionHeight(states, claimable, heights.all()),
                          "fill-extrusion-base": 0, "fill-extrusion-opacity": 1] as [String: Any]]
    }
    private func applyExtrusion() {
        guard let map = style, map.layerExists(withId: Self.building3d) else { return }
        let states = state.replay()
        let replaced = miniatureLayer ? miniatures.map { $0.id } : []
        set(map, Self.building3d, "filter", ParcelPayload.withoutMiniatures(replaced))
        set(map, Self.building3d, "fill-extrusion-color", ParcelPayload.extrusionColor(states, claimable))
        set(map, Self.building3d, "fill-extrusion-height", ParcelPayload.extrusionHeight(states, claimable, heights.all()))
    }
    /// C-311: the buildings stand up only while the map is tilted; flat, the layer is hidden and our lights are off.
    private func applyTilt() {
        guard !closed, let map = style else { return }
        if !map.layerExists(withId: Self.building3d) { setLights(map, false); return }
        let next = ParcelPayload.extrusionOpacity(map.cameraState.pitch)
        if next == extrusionOpacity { return }
        let shown = next > 0
        let models = map.layerExists(withId: Self.miniaturesLayer)
        if shown != (extrusionOpacity > 0) {
            set(map, Self.building3d, "visibility", shown ? "visible" : "none")
            if models { set(map, Self.miniaturesLayer, "visibility", shown ? "visible" : "none") }
            if shown { heightsDirty = true } // Tiles loaded while flat were never read.
            orderForTilt(map, shown)
        }
        if shown { set(map, Self.building3d, "fill-extrusion-opacity", next) }
        if shown && models { set(map, Self.miniaturesLayer, "model-opacity", next) }
        extrusionOpacity = next
        setLights(map, shown)
    }
    /// C-311#31 第 3 条: tilted, the fills and the 3D buildings sit under the base map's first text label; C-355: the
    /// miniatures over the house numbers. Flat, the fills go back under our address labels.
    private func orderForTilt(_ map: MapboxMap, _ tilted: Bool) {
        let moving = [Self.buildingFill, Self.highlightFill, Self.building3d, Self.miniaturesLayer].filter { map.layerExists(withId: $0) }
        let layers = map.allLayerIdentifiers.map { ($0.id, $0.type.rawValue) }
        let hasText = { (id: String) in map.layerProperty(for: id, property: "text-field").kind != .undefined }
        let anchor = tilted ? ParcelPayload.firstBaseLabel(layers, hasText) : (map.layerExists(withId: Self.addresses) ? Self.addresses : nil)
        guard let anchor else { NSLog("[MapUnderlay] DYNAMIC_BUILDINGS_3D no label to go under (tilted=\(tilted))"); return }
        let overNumbers = tilted ? ParcelPayload.labelOverNumbers(layers, { id in
            ParcelPayload.numberLabel(id, ParcelJSON.stringify(map.layerProperty(for: id, property: "text-field").value))
        }, hasText) : nil
        for id in moving {
            do { try map.moveLayer(withId: id, to: .below(id == Self.miniaturesLayer ? overNumbers ?? anchor : anchor)) } catch {
                NSLog("[MapUnderlay] DYNAMIC_BUILDINGS_3D move \(id) refused: \(error)")
            }
        }
    }
    /// V-1129: flat again, the style's own lights come back; ours light the flat ground exactly as unlit.
    private func setLights(_ map: MapboxMap, _ on: Bool) {
        if on == lightsOn { return }
        do {
            if on {
                if styleLights == nil {
                    styleLights = map.allLightIdentifiers.map { info in
                        let names = ["flat": ["anchor", "color", "intensity", "position"], "ambient": ["color", "intensity"],
                                     "directional": ["color", "intensity", "direction", "cast-shadows", "shadow-intensity"]][info.type.rawValue] ?? []
                        var properties: [String: Any] = [:]
                        for name in names {
                            let value = map.lightPropertyValue(for: info.id, property: name)
                            if value.kind != .undefined { properties[name] = value.value }
                        }
                        return (info.id, info.type.rawValue, properties)
                    }
                }
                var ambient = AmbientLight(id: "gensen-ambient")
                ambient.color = .constant(StyleColor(.white)); ambient.intensity = .constant(ParcelPayload.ambientIntensity)
                var sun = DirectionalLight(id: "gensen-sun")
                sun.color = .constant(StyleColor(.white)); sun.intensity = .constant(ParcelPayload.sunIntensity)
                sun.direction = .constant([ParcelPayload.sunAzimuthDeg, ParcelPayload.sunPolarDeg]); sun.castShadows = .constant(false)
                try map.setLights(ambient: ambient, directional: sun)
            } else {
                try restoreLights(map)
            }
        } catch {
            NSLog("[MapUnderlay] DYNAMIC_BUILDINGS_3D lights refused: \(error)")
        }
        lightsOn = on
    }
    /// Streets v12 has no lights of its own: the classic flat light, which lights only 3D layers, as before ours.
    private func restoreLights(_ map: MapboxMap) throws {
        let own = styleLights ?? []
        if let ambient = own.first(where: { $0.type == "ambient" }), let sun = own.first(where: { $0.type == "directional" }) {
            try map.setLights(ambient: AmbientLight(id: ambient.id), directional: DirectionalLight(id: sun.id))
        } else {
            try map.setLights(FlatLight(id: own.first(where: { $0.type == "flat" })?.id ?? "gensen-flat"))
        }
        for light in own { for (name, value) in light.properties { try? map.setLightProperty(for: light.id, property: name, value: value) } }
    }

    /// C-311: once the map is idle with the 3D buildings shown and new building tiles have loaded, read the visible Mapbox
    /// buildings' heights and DataSF footprints in one rendered query of the screen, and update the height expression once.
    private func refreshHeights() {
        guard let cfg = config, !closed, state.active, cfg.buildingSource == "datasf", extrusionOpacity > 0, heightQuery == nil,
              let view, let map = style else { return }
        let size = view.bounds.size
        if !heightsDirty, let last = heightsAt {
            let seen = map.point(for: last)
            if ParcelPayload.heightsMoved(seen.x - size.width / 2, seen.y - size.height / 2, size.width, size.height,
                                          map.cameraState.zoom - heightsZoom) { heightsDirty = true }
        }
        guard heightsDirty, let source = sources["buildings"], loaded.contains(source), map.cameraState.zoom >= cfg.minZoom,
              map.layerExists(withId: Self.buildingFill) else { return }
        let layers = [Self.mapboxBuildings].filter { map.layerExists(withId: $0) } + [Self.buildingFill]
        heights.reset(source)
        heightsDirty = false
        heightsAt = map.cameraState.center; heightsZoom = map.cameraState.zoom
        let turn = state.epoch
        heightTurn += 1
        let mine = heightTurn
        heightQuery = map.queryRenderedFeatures(with: CGRect(origin: .zero, size: size),
                                                options: RenderedQueryOptions(layerIds: layers, filter: nil)) { [weak self] response in
            guard let self, mine == self.heightTurn else { return }
            self.heightQuery = nil
            guard !self.closed, self.state.accepts(turn), self.sources["buildings"] == source, self.heights.source == source else { return }
            guard case .success(let hits) = response else { self.heightsDirty = true; return }
            var mapbox: [ParcelBuildingHeights.Building] = []
            var footprints: [ParcelBuildingHeights.Footprint] = []
            for hit in hits {
                let feature = hit.queriedFeature.feature
                if hit.queriedFeature.source == source && hit.layers.contains(Self.buildingFill) {
                    guard let parcel = Self.string(feature.properties?["block_id"] ?? nil), ParcelPayload.validId(parcel) else { continue }
                    footprints += Self.shapes(feature.geometry).map { ParcelBuildingHeights.Footprint(parcel: parcel, shape: $0) }
                } else if hit.queriedFeature.source == Self.mapboxSource && hit.layers.contains(Self.mapboxBuildings) {
                    guard case .number(let height)?? = feature.properties?["height"] else { continue }
                    mapbox += Self.shapes(feature.geometry).map { ParcelBuildingHeights.Building(shape: $0, height: height) }
                }
            }
            if !self.heights.update(mapbox, footprints).isEmpty { self.applyExtrusion() }
        }
    }
    /// Each polygon's outer ring; holes do not change which building a centre falls in for these footprints.
    private static func shapes(_ geometry: Geometry?) -> [ParcelBuildingHeights.Shape] {
        let rings: [[LocationCoordinate2D]]
        switch geometry {
        case .polygon(let polygon)?: rings = polygon.coordinates.first.map { [$0] } ?? []
        case .multiPolygon(let multi)?: rings = multi.coordinates.compactMap { $0.first }
        default: rings = []
        }
        return rings.filter { $0.count >= 3 }.compactMap { ring in ParcelBuildingHeights.Shape(ring.flatMap { [$0.longitude, $0.latitude] }) }
    }
    private func cancelHeights() { heightTurn += 1; heightQuery?.cancel(); heightQuery = nil; heightsDirty = true; heightsAt = nil }

    /// C-130 (C-129#6): the DataSF buildings drawn in Mapbox's own building paint right above Mapbox's building layer, which
    /// turns lighter beneath them, so the selected/own/other fills sit exactly on a visible building.
    private func installBuildingBase(_ map: MapboxMap, _ buildings: String, _ minZoom: Double) -> Bool {
        let mapbox = map.layerExists(withId: Self.mapboxBuildings)
        let position: LayerPosition = mapbox ? .above(Self.mapboxBuildings) : .below(Self.buildingFill)
        guard addLayer(map, ["id": Self.buildingBase, "type": "fill", "source": buildings, "minzoom": minZoom,
                             "paint": ["fill-opacity": 1] as [String: Any]], position) else { return false }
        func copy(_ property: String, _ fallback: String) {
            let own = mapbox ? map.layerProperty(for: Self.mapboxBuildings, property: property) : nil
            if let own, own.kind != .undefined, (try? map.setLayerProperty(for: Self.buildingBase, property: property, value: own.value)) != nil { return }
            try? map.setLayerProperty(for: Self.buildingBase, property: property, value: fallback)
        }
        copy("fill-color", ParcelPayload.buildingBaseColor)
        copy("fill-outline-color", ParcelPayload.buildingBaseOutline)
        if mapbox && fadedBuildings == nil {
            fadedBuildings = map.layerProperty(for: Self.mapboxBuildings, property: "fill-opacity").value
            set(map, Self.mapboxBuildings, "fill-opacity", ParcelPayload.mapboxBuildingOpacity(minZoom))
        }
        return true
    }
    private func restoreMapboxBuildings() {
        guard let original = fadedBuildings else { return }
        if let map = style, map.layerExists(withId: Self.mapboxBuildings) { set(map, Self.mapboxBuildings, "fill-opacity", original) }
        fadedBuildings = nil
    }

    /// C-130: the starter zone marker for this generation; "" removes it. A malformed zone is reported and not drawn.
    func setStarterZone(_ generation: Int64, _ raw: String) {
        if closed || !state.active || generation != state.generation { return }
        do { zone = try ParcelPayload.starterZone(raw) } catch {
            zone = nil; installZone(); self.error(generation, state.epoch, "invalid_starter_zone"); return
        }
        installZone()
    }
    /// The zone's own source and layers just under the base style's labels; not hit-tested.
    private func installZone() {
        guard let map = style else { return }
        removeZone(map)
        guard let marker = zone else { return }
        guard addSource(map, Self.zoneSource, ["type": "geojson", "data": ParcelPayload.starterZoneGeoJson(marker)]) else {
            error(state.generation, state.epoch, "starter_zone_failed"); return
        }
        // Above the base style's last non-label layer (roads, boundaries), i.e. under its label block.
        let ours = Set(Self.layers + Self.zoneLayers)
        let ground = map.allLayerIdentifiers.last { $0.type != .symbol && !ours.contains($0.id) }?.id
        let mask: [String: Any] = ["id": Self.zoneMask, "type": "fill", "source": Self.zoneSource, "filter": ["==", ["get", "kind"], "mask"],
                                   "paint": ["fill-color": marker.maskColor, "fill-opacity": marker.maskOpacity] as [String: Any]]
        let edge: [String: Any] = ["id": Self.zoneEdge, "type": "line", "source": Self.zoneSource, "filter": ["==", ["get", "kind"], "edge"],
                                   "layout": ["line-join": "round", "line-cap": "round"],
                                   "paint": ["line-color": marker.lineColor, "line-width": marker.lineWidth, "line-dasharray": [2, 1.5]] as [String: Any]]
        if !addLayer(map, mask, ground.map { .above($0) } ?? .at(0)) || !addLayer(map, edge, .above(Self.zoneMask)) {
            removeZone(map); error(state.generation, state.epoch, "starter_zone_failed")
        }
    }
    private func removeZone(_ map: MapboxMap) {
        for layer in Self.zoneLayers.reversed() where map.layerExists(withId: layer) { try? map.removeLayer(withId: layer) }
        if map.sourceExists(withId: Self.zoneSource) { try? map.removeSource(withId: Self.zoneSource) }
    }
    private func hidePlaceIcons(_ map: MapboxMap) {
        for id in Self.placeIconLayers where hiddenPlaces[id] == nil && map.layerExists(withId: id) {
            hiddenPlaces[id] = map.layerProperty(for: id, property: "visibility").value
            set(map, id, "visibility", "none")
        }
    }
    /// C-145: the place icons stay hidden while the parcel layers are cleared and come back only on close() or here (the
    /// city palette of another map page).
    func releasePlaceIcons() {
        if closed || state.active { return }
        restorePlaceIcons()
    }
    private func restorePlaceIcons() {
        if let map = style { for (id, visibility) in hiddenPlaces where map.layerExists(withId: id) { set(map, id, "visibility", visibility) } }
        hiddenPlaces.removeAll()
    }

    /// C-314: the parcel miniatures for this generation (an empty list clears them). A malformed batch is reported.
    func setMiniatures(_ generation: Int64, _ raw: String) {
        if closed || !state.active || generation != state.generation { return }
        let next: [ParcelMiniature]
        do { next = try ParcelPayload.miniatures(raw) } catch { self.error(generation, state.epoch, "invalid_miniatures"); return }
        if next == miniatures { return }
        miniatures = next
        guard let map = style, miniatureLayer, map.sourceExists(withId: Self.miniatureSource) else { return } // install() applies them.
        do { try map.setSourceProperty(for: Self.miniatureSource, property: "data", value: ParcelPayload.miniatureGeoJson(miniatures)) } catch {
            NSLog("[MapUnderlay] DYNAMIC_MINIATURES data refused: \(error)")
        }
        applyExtrusion()
    }
    private func miniatureUri(_ name: String) -> String? {
        Bundle.main.url(forResource: "gensen_mini_\(name)", withExtension: "glb")?.absoluteString
    }
    /// C-314: the C-313 parts as style models, their source and the model layer right above the 3D buildings, hidden until
    /// the map tilts. Without the packaged parts or if Mapbox refuses any of it, no layer: the parcels keep their 3D buildings.
    private func installMiniatures(_ map: MapboxMap, _ minZoom: Double) {
        miniatureLayer = false
        guard map.layerExists(withId: Self.building3d), miniatureAssets else { return }
        for name in ParcelPayload.miniatureModels where !ParcelPayload.undrawnMiniatures.contains(name) { // C-850: no base is drawn.
            let id = ParcelPayload.miniatureModelId(name)
            if map.hasStyleModel(modelId: id) { continue }
            do { try map.addStyleModel(modelId: id, modelUri: miniatureUri(name)!) } catch {
                NSLog("[MapUnderlay] DYNAMIC_MINIATURES model \(name) refused: \(error)"); return
            }
        }
        guard addSource(map, Self.miniatureSource, ["type": "geojson", "data": ParcelPayload.miniatureGeoJson(miniatures)]) else { return }
        guard addLayer(map, ParcelPayload.miniatureLayer(Self.miniaturesLayer, Self.miniatureSource, minZoom), .above(Self.building3d)) else {
            try? map.removeSource(withId: Self.miniatureSource); return
        }
        // Optional: keep every part (Mapbox may thin out models far away); older SDKs lack it.
        try? map.setLayerProperty(for: Self.miniaturesLayer, property: "model-allow-density-reduction", value: false)
        miniatureLayer = true
        applyExtrusion()
    }

    func setClaims(_ generation: Int64, _ raw: String) {
        if closed || !state.active || generation != state.generation { return }
        let next: [(id: String, nickname: String)]
        do { next = try ParcelPayload.claims(raw) } catch { self.error(generation, state.epoch, "invalid_claims"); return }
        if next.elementsEqual(claims, by: { $0 == $1 }) { return }
        claims = next
        guard let map = style, map.layerExists(withId: Self.claimNames) else { return } // install() applies the latest names.
        if !set(map, Self.claimNames, "filter", ParcelPayload.claimFilter(claims))
            || !set(map, Self.claimNames, "text-field", ParcelPayload.claimLabel(claims)) {
            error(generation, state.epoch, "claims_update_failed")
        }
    }
    private func buildingLayers() -> [String]? {
        guard let cfg = config, let map = style else { return nil }
        let ids = cfg.buildingSource == "mapbox" ? cfg.mapboxBuildingLayers : [Self.buildingFill]
        let layers = map.allLayerIdentifiers
        return ids.allSatisfy { id in layers.contains { $0.id == id && ($0.type == .fill || $0.type == .fillExtrusion) } } ? ids : nil
    }
    func setBuildingHighlight(_ generation: Int64, _ key: String, _ parcelId: String = "") {
        if closed || !state.active || generation != state.generation { return }
        let geometry = key.isEmpty ? nil : buildingSelection.lookup(generation, state.epoch, key)
        if !key.isEmpty && geometry == nil { error(generation, state.epoch, "stale_building_key"); return }
        guard let id = sources["highlight"], let map = style else { return }
        let failed: Bool
        if config?.buildingSource == "datasf" {
            let picked = geometry == nil || !ParcelPayload.validId(parcelId) ? "" : parcelId
            if picked != claimable { claimable = picked; applyExtrusion() }
            failed = !set(map, Self.highlightFill, "filter", ParcelPayload.buildingFilter(picked))
        } else {
            var data: Any = ParcelPayload.emptyCollection
            if let geometry, let encoded = try? JSONEncoder().encode(FeatureCollection(features: [Feature(geometry: geometry)])),
               let object = try? JSONSerialization.jsonObject(with: encoded) { data = object }
            failed = (try? map.setSourceProperty(for: id, property: "data", value: data)) == nil
        }
        if failed { error(generation, state.epoch, "highlight_failed") }
        if key.isEmpty { buildingSelection.clear() }
    }
    func queryAt(_ requestId: Int64, _ generation: Int64, _ x: Double, _ y: Double) {
        if closed || !state.active || generation != state.generation { return }
        guard let cfg = config else { return }
        query?.cancel(); query = nil; waiting.drop(); state.invalidateQueries()
        setBuildingHighlight(generation, "")
        let size = view?.bounds.size ?? .zero
        if !x.isFinite || !y.isFinite || !(0...1).contains(x) || !(0...1).contains(y) || size.width <= 0 || size.height <= 0 {
            failQuery(requestId, generation, "invalid_point"); return
        }
        guard let ticket = state.query(generation) else { failQuery(requestId, generation, "loading"); return }
        let tap = WaitingQuery(requestId, generation, x, y, ticket, cameraRevision)
        if queryReady(cfg) { runQuery(tap); return }
        // C-27: tiles of a just-panned view are still settling. Answer once the map is idle instead of failing the tap.
        waiting.park(tap)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.idleWait) { [weak self] in
            guard let self, self.waiting.expire(tap), !self.closed, self.state.current(ticket) else { return }
            self.failQuery(requestId, generation, "loading")
        }
    }
    private func settled() -> Bool { mapIdle || settle.settled }
    private func queryReady(_ cfg: ParcelSourceConfig) -> Bool {
        settled() && (cfg.buildingSource != "datasf" || sources["buildings"].map(loaded.contains) == true)
    }
    private func resumeWaiting() {
        guard let cfg = config, let tap = waiting.resume(queryReady(cfg)) else { return }
        if !closed && state.current(tap.ticket) { runQuery(tap) }
    }
    private func failQuery(_ requestId: Int64, _ generation: Int64, _ code: String) {
        result(requestId, generation, state.epoch, ParcelPayload.answer([], [], kind: "none", buildingSource: config?.buildingSource ?? "",
                                                                        buildingKey: "", error: code))
    }
    private func runQuery(_ tap: WaitingQuery) {
        guard let cfg = config, let view else { return }
        let fail = { (code: String) in self.failQuery(tap.requestId, tap.generation, code) }
        if tap.revision != cameraRevision { fail("camera_changed"); return }
        if cfg.buildingSource == "mapbox" && mapboxLoadFailed { fail("building_load_failed"); return }
        guard let buildingIds = buildingLayers() else { fail("building_layer_unavailable"); return }
        guard let source = sources["parcels"] else { return }
        let screen = CGPoint(x: tap.x * view.bounds.width, y: tap.y * view.bounds.height)
        // C-360: tilted, a miniature building in front of the finger picks its own parcel (ParcelMiniaturePick).
        if let hit = miniatureHit(screen) { queryMiniature(tap, cfg, hit, source); return }
        queryGround(tap, cfg, buildingIds, source, screen)
    }
    /// The shown miniature building (or own base, Q-587) the line from the camera through [screen] meets first.
    private func miniatureHit(_ screen: CGPoint) -> ParcelMiniaturePick.Hit? {
        guard miniatureLayer, extrusionOpacity > 0, !miniatures.isEmpty, let map = style, map.layerExists(withId: Self.miniaturesLayer),
              map.cameraState.zoom >= (config?.minZoom ?? 0) else { return nil }
        let ground = map.coordinate(for: screen)
        // Over the horizon Mapbox clamps the ground point: it is not under the finger then, so no line to test.
        let back = map.point(for: ground)
        if hypot(back.x - screen.x, back.y - screen.y) > 2 { return nil }
        let camera = map.freeCameraOptions
        let eye = camera.location
        guard CLLocationCoordinate2DIsValid(eye), camera.altitude > 0 else { return nil }
        let own = Set(state.replay().filter { $0.state.own }.map { $0.id }) // Q-587: one's own base selects one's own parcel.
        return ParcelMiniaturePick.pick(miniatures, groundLng: ground.longitude, groundLat: ground.latitude, cameraLng: eye.longitude,
                                        cameraLat: eye.latitude, cameraAltitude: camera.altitude, own: own)
    }
    private func sourceLayers(_ cfg: ParcelSourceConfig) -> [String]? { cfg.sourceType == "vector" ? cfg.sourceLayer.map { [$0] } : nil }
    /// C-360/C-860: the hit miniature's parcel, answered as a building tap whose volatile geometry is the part's footprint;
    /// its properties from the parcel source's loaded tiles by its id. Not in any loaded tile: the ground point instead.
    private func queryMiniature(_ tap: WaitingQuery, _ cfg: ParcelSourceConfig, _ hit: ParcelMiniaturePick.Hit, _ source: String) {
        guard let map = style else { return }
        let fail = { (code: String) in self.failQuery(tap.requestId, tap.generation, code) }
        let ring = ParcelMiniaturePick.footprint(hit.part)
        query = map.querySourceFeatures(for: source, options: SourceQueryOptions(sourceLayerIds: sourceLayers(cfg),
                                                                                 filter: ParcelPayload.buildingFilter(hit.id))) { [weak self] response in
            guard let self, !self.closed, self.state.current(tap.ticket), self.sources["parcels"] == source else { return }
            if tap.revision != self.cameraRevision { fail("camera_changed"); return }
            guard case .success(let features) = response else { fail("query_failed"); return }
            let found = ParcelPayload.parcelProperties(hit.id, features.compactMap { Self.properties($0.queriedFeature.feature.properties) })
            guard let found else {
                NSLog("[MapUnderlay] DYNAMIC_MINIATURE_PICK \(hit.id) not in the loaded parcel tiles; ground point instead")
                guard let buildingIds = self.buildingLayers(), let view = self.view else { fail("building_layer_unavailable"); return }
                self.queryGround(tap, cfg, buildingIds, source, CGPoint(x: tap.x * view.bounds.width, y: tap.y * view.bounds.height)); return
            }
            NSLog("[MapUnderlay] DYNAMIC_MINIATURE_PICK \(hit.id) \(hit.part.model)")
            let geometry = Geometry.polygon(Polygon([ring.map { CLLocationCoordinate2D(latitude: $0.1, longitude: $0.0) }]))
            let key = self.buildingSelection.remember(tap.ticket, geometry)
            self.result(tap.requestId, tap.generation, tap.ticket.epoch,
                        ParcelPayload.answer([hit.id], [found], kind: "building", buildingSource: cfg.buildingSource, buildingKey: key, error: ""))
        }
    }
    private func queryGround(_ tap: WaitingQuery, _ cfg: ParcelSourceConfig, _ buildingIds: [String], _ source: String, _ screen: CGPoint) {
        guard let map = style else { return }
        let fail = { (code: String) in self.failQuery(tap.requestId, tap.generation, code) }
        // One rendered-query snapshot: same pixel/camera for building priority and its game parcel candidates.
        query = map.queryRenderedFeatures(with: screen, options: RenderedQueryOptions(layerIds: [Self.fill] + buildingIds, filter: nil)) { [weak self] response in
            guard let self, !self.closed, self.state.current(tap.ticket), self.sources["parcels"] == source else { return }
            if tap.revision != self.cameraRevision { fail("camera_changed"); return }
            guard case .success(let hits) = response else { fail("query_failed"); return }
            var found: [(String, [String: Any])] = []
            var building: Geometry?
            var farm: String?
            for hit in hits {
                let feature = hit.queriedFeature.feature
                if hit.queriedFeature.source == source && hit.layers.contains(Self.fill)
                    && (cfg.sourceType != "vector" || hit.queriedFeature.sourceLayer == cfg.sourceLayer) {
                    guard let properties = Self.properties(feature.properties), let safe = ParcelPayload.publicProperties(properties),
                          let id = safe["block_id"] as? String else { continue }
                    if let index = found.firstIndex(where: { $0.0 == id }) { found[index].1 = safe } else { found.append((id, safe)) }
                } else if building == nil && hit.layers.contains(where: buildingIds.contains)
                            && (cfg.buildingSource == "mapbox" || hit.queriedFeature.source == self.sources["buildings"]) {
                    switch feature.geometry {
                    case .polygon?, .multiPolygon?:
                        building = feature.geometry
                        // C-867: a DataSF building is one farm's; Mapbox's own buildings are no farm's.
                        if cfg.buildingSource == "datasf" { farm = ParcelPayload.buildingParcel(Self.properties(feature.properties)) }
                    default:
                        break
                    }
                }
            }
            guard let owner = farm, !found.contains(where: { $0.0 == owner }) else {
                self.answerGround(tap, cfg, building, ParcelPayload.groundParcels(found, farm, nil)); return
            }
            // C-867: the building's farm is not under the finger: read it from the parcel source's loaded tiles by its id.
            self.query = map.querySourceFeatures(for: source, options: SourceQueryOptions(sourceLayerIds: self.sourceLayers(cfg),
                                                                                          filter: ParcelPayload.buildingFilter(owner))) { [weak self] sourced in
                guard let self, !self.closed, self.state.current(tap.ticket), self.sources["parcels"] == source else { return }
                if tap.revision != self.cameraRevision { fail("camera_changed"); return }
                guard case .success(let features) = sourced else { fail("query_failed"); return }
                let own = ParcelPayload.parcelProperties(owner, features.compactMap { Self.properties($0.queriedFeature.feature.properties) })
                NSLog("[MapUnderlay] DYNAMIC_BUILDING_PICK \(owner) \(own == nil ? "not in the loaded parcel tiles; the parcels under the finger instead" : "off its lot")")
                self.answerGround(tap, cfg, building, ParcelPayload.groundParcels(found, owner, own))
            }
        }
    }
    /// A ground tap's answer: a building tap if a building is under the finger (q336), else the parcels under it, if any.
    private func answerGround(_ tap: WaitingQuery, _ cfg: ParcelSourceConfig, _ building: Geometry?, _ found: [(String, [String: Any])]) {
        if found.count > 32 { failQuery(tap.requestId, tap.generation, "too_many_candidates"); return }
        if building != nil && found.isEmpty { failQuery(tap.requestId, tap.generation, "building_without_parcel"); return }
        let key = building.map { buildingSelection.remember(tap.ticket, $0) } ?? ""
        result(tap.requestId, tap.generation, tap.ticket.epoch,
               ParcelPayload.answer(found.map { $0.0 }, found.map { $0.1 }, kind: building != nil ? "building" : found.isEmpty ? "none" : "parcel",
                                    buildingSource: cfg.buildingSource, buildingKey: key, error: ""))
    }
    func setInteractive(_ value: Bool) {
        state.setInteractive(value)
        if !value {
            query?.cancel(); query = nil; waiting.drop()
            if state.active { setBuildingHighlight(state.generation, "") }
        }
    }
    func clear(_ generation: Int64) {
        if closed || !state.clear(generation) { return }
        query?.cancel(); query = nil; waiting.drop(); config = nil; claims = []; zone = nil; miniatures = []
        removeLayers()
    }
    private func removeLayers() {
        if let map = style {
            for layer in Self.layers.reversed() where map.layerExists(withId: layer) { try? map.removeLayer(withId: layer) }
            // The building source outlives its layer (C-118); only close() or a new URL/style drops it.
            for (kind, id) in sources where kind != "buildings" && map.sourceExists(withId: id) { try? map.removeSource(withId: id) }
            if map.sourceExists(withId: Self.miniatureSource) { try? map.removeSource(withId: Self.miniatureSource) } // Its models stay.
            removeZone(map)
            setLights(map, false)
        }
        miniatureLayer = false
        claimable = ""; extrusionOpacity = 0; cancelHeights()
        restoreMapboxBuildings() // Place icons stay hidden (C-145): only close() and releasePlaceIcons() restore them.
        sources.removeAll(); loaded.removeAll(); buildingSelection.clear(); settle.reset([]); sourceTimeout.reset()
    }
    func close() {
        if closed { return }
        _ = state.clear(state.generation)
        closed = true; query?.cancel(); query = nil; waiting.drop()
        cancelables.removeAll(); config = nil; claims = []
        removeLayers(); dropBuildings(); restorePlaceIcons()
    }

    private static func string(_ value: JSONValue?) -> String? {
        if case .string(let text)? = value { return text }
        return nil
    }
    /// A feature's properties as JSONSerialization values, for ParcelPayload.
    private static func properties(_ object: JSONObject?) -> [String: Any]? {
        guard let object else { return nil }
        func plain(_ value: JSONValue?) -> Any {
            switch value {
            case .string(let text)?: return text
            case .number(let n)?: return NSNumber(value: n)
            case .boolean(let b)?: return NSNumber(value: b)
            case .array(let list)?: return list.map(plain)
            case .object(let map)?: return map.mapValues(plain)
            default: return NSNull()
            }
        }
        return object.mapValues(plain)
    }
}
