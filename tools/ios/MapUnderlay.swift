// iOS 地图垫底层：Android GodotMapPlugin 的孪生（PoC 形态）。
// 职责：Mapbox MapView 垫在 Godot 透明视图之下 + UIKit 链透明化（G3 已验证）+
//      本机 UDP(46464) 接收 GDScript 指令（Mapbox v11 纯 Swift API，PoC 用回环桥，
//      正式化时迁 GDExtension/插件）。
// 协议（UTF-8 文本，'|' 分隔）：
//   Godot → 本层：CREATE|token|lat|lng|zoom ／ CAM|lat|lng|zoom|bearing|pitch ／ VIS|0/1 ／ LANG|locale ／ POIS|request_id
//                 ／ TELEM|0/1（Licenses › Mapbox › Share anonymous map usage, q(133) v3）
//                 ／ CITYSTYLE|0/1（城市配色，同 Android setCityStyle；SGODOT-356）
//                 ／ LOC（定位，同 Android startLocation；SEN-C-884）
//                 ／ PLACES|0（藏起地点图标，同 Android ParcelMapController.hidePlaceIcons；CITYSTYLE 先放回，SEN-C-884）
//                 ／ OCCLUDE|#rrggbb（地图藏起时窗口底色，同 Android setMapOcclusionColor；SEN-C-885）
//                 ／ 地块层（同 Android setParcelSources 等，ParcelMapController.swift；SEN-C-885）：PSRC|gen|config ／
//                    PQUERY|request|gen|x|y（0–1）／ PSTATES|gen|batch ／ PCLAIMS|gen|claims ／ PHL|gen|key|parcel ／
//                    PZONE|gen|zone ／ PMINI|gen|miniatures ／ PCLEAR|gen
//   本层 → Godot：PREADY|gen|style|json ／ PRESULT|request|gen|style|json ／ PERROR|gen|style|code（同 Android 的 parcel_* 信号）
//   两个方向超过约 7 KB 的一条都拆成 PART|id|index|count|<UTF-8 字节>（按 id 收齐拼回再处理；SEN-C-885）
//   本层 → Godot：POIS|request_id|part|parts|{"features":[...]}（一次查询拆成多包，每包不超过约 7 KB；Godot 收齐再拼）
//   本层 → Godot：READY|pixelRatio（样式加载完成后，答复 CREATE 的来源端口）
//   本层 → Godot：LOC|lat|lng|accuracy（定位，米）／ LOC|pending（等授权或首个定位）／ LOC|denied（未授权，不再问）
import UIKit
import Network
import CoreLocation
// The ornaments' visibility is Mapbox's restricted API (q(133) v3: the logo and ⓘ off for the demo, user's call;
// SPI is outside Mapbox's compatibility promise, so an SDK update may rename it).
@_spi(Restricted) import MapboxMaps

@objc(MapUnderlay)
class MapUnderlay: NSObject {
    @objc static let shared = MapUnderlay()

    private var mapView: MapView?
    private var listener: NWListener?
    private var listenerReady = false
    private var listenerRetry: DispatchWorkItem?
    private var listenerRetryAttempt = 0
    private var started = false
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    private var replyConn: NWConnection?
    private var cancelables = Set<AnyCancelable>()
    private var mapLocale = Locale(identifier: "zh-Hans")
    private var styleLoaded = false
    private var cityStyle = false
    /// (layer, property) → the style's own value, put back when the city colours go off.
    private var originalCityProperties: [String: (layer: String, property: String, value: Any)] = [:]
    /// The dynamic farm map's place icons (C-103#17: no place icons on it), as Android's ParcelMapController.
    private static let placeIconLayers = ["poi-label", "transit-label", "airport-label", "natural-point-label"]
    private var placeIconsHidden = false
    /// Place icon layer → its visibility before it was hidden.
    private var hiddenPlaces: [String: Any] = [:]
    private var locationManager: CLLocationManager?
    private var locationWanted = false
    private var locationStarted = false
    /// SEN-C-885: the dynamic farm parcel layers (Android's ParcelMapController), made with the map.
    private var parcels: ParcelMapController?
    private var mapSceneVisible = true
    private var appActive = true
    /// What the window shows while the map is hidden (Android's mapOcclusionColor, the same default).
    private var occlusionColor = UIColor(red: 0x20 / 255.0, green: 0x20 / 255.0, blue: 0x20 / 255.0, alpha: 1)
    /// PART packets being put back together, by peer and message id: (count, index → bytes).
    private var partials: [ObjectIdentifier: (id: Int, count: Int, parts: [Int: Data])] = [:]
    private var partSerial = 0
    /// Loopback datagrams stay under ~7 KB (as POIS's parts).
    private static let partBytes = 7000

    @objc class func setup() {
        shared.start()
    }

    private func start() {
        guard !started else { return }
        started = true
        NotificationCenter.default.addObserver(self, selector: #selector(becameActive),
                name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(resignedActive),
                name: UIApplication.willResignActiveNotification, object: nil)
        applyTransparency()
        startListener()
    }

    @objc private func becameActive() {
        if !listenerReady { restartListener() }
        applyTransparency()
        appActive = true
        applyPresentation()
    }

    /// As Android's onPause: a tap in flight while the app leaves is not answered (ParcelLayerState.setInteractive).
    @objc private func resignedActive() {
        appActive = false
        applyPresentation()
    }

    // MARK: - UDP 桥

    private func startListener() {
        guard listener == nil else { return }
        do {
            let parameters = NWParameters.udp
            // This is an in-process bridge. It does not need a LAN listener.
            parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: 46464)
            let l = try NWListener(using: parameters)
            listener = l
            listenerReady = false
            l.stateUpdateHandler = { [weak self, weak l] state in
                guard let self, let l, self.listener === l else { return }
                switch state {
                case .ready:
                    self.listenerReady = true
                    self.listenerRetryAttempt = 0
                    self.listenerRetry?.cancel()
                    self.listenerRetry = nil
                    NSLog("[MapUnderlay] listener ready on loopback udp/46464")
                case .failed(let error):
                    NSLog("[MapUnderlay] listener failed: \(error); will retry")
                    self.listener = nil
                    self.listenerReady = false
                    l.cancel()
                    self.scheduleListenerRetry()
                case .waiting(let error):
                    self.listenerReady = false
                    NSLog("[MapUnderlay] listener waiting: \(error)")
                    self.scheduleListenerRetry()
                case .cancelled:
                    self.listener = nil
                    self.listenerReady = false
                    self.scheduleListenerRetry()
                default:
                    break
                }
            }
            l.newConnectionHandler = { [weak self] conn in
                guard let self else { conn.cancel(); return }
                self.connections[ObjectIdentifier(conn)] = conn
                conn.stateUpdateHandler = { [weak self, weak conn] state in
                    guard let self, let conn else { return }
                    switch state {
                    case .failed, .cancelled:
                        self.connections.removeValue(forKey: ObjectIdentifier(conn))
                        if self.replyConn === conn { self.replyConn = nil }
                    default:
                        break
                    }
                }
                conn.start(queue: .main)
                self.receiveLoop(conn)
            }
            l.start(queue: .main)
        } catch {
            NSLog("[MapUnderlay] listener error: \(error)")
            scheduleListenerRetry()
        }
    }

    private func scheduleListenerRetry() {
        guard listenerRetry == nil else { return }
        let delay = min(Double(listenerRetryAttempt + 1), 4.0)
        listenerRetryAttempt += 1
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.listenerRetry = nil
            guard !self.listenerReady,
                  UIApplication.shared.applicationState != .background else { return }
            self.restartListener()
        }
        listenerRetry = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func restartListener() {
        listenerRetry?.cancel()
        listenerRetry = nil
        let previous = listener
        listener = nil
        listenerReady = false
        replyConn = nil
        let peers = Array(connections.values)
        connections.removeAll()
        peers.forEach { $0.cancel() }
        previous?.cancel()
        startListener()
    }

    private func receiveLoop(_ conn: NWConnection) {
        conn.receiveMessage { [weak self] data, _, _, error in
            guard let self else { conn.cancel(); return }
            if let error {
                // A closed Godot scene can retire a peer. Re-reading a failed
                // NWConnection would otherwise spin on the main queue.
                NSLog("[MapUnderlay] bridge peer closed: \(error)")
                if self.replyConn === conn { self.replyConn = nil }
                conn.cancel()
                return
            }
            if let d = data { self.receive(d, from: conn) }
            self.receiveLoop(conn)
        }
    }

    /// A whole message, or one PART of a long one (put back together by id before it is handled).
    private func receive(_ data: Data, from conn: NWConnection) {
        let head = Data("PART|".utf8)
        guard data.starts(with: head) else {
            if let s = String(data: data, encoding: .utf8) { handle(s, from: conn) }
            return
        }
        // PART|id|index|count|bytes: the header is ASCII up to the fourth '|'.
        var bars: [Int] = []
        for (i, byte) in data.enumerated() where byte == UInt8(ascii: "|") {
            bars.append(i)
            if bars.count == 4 { break }
        }
        guard bars.count == 4, let header = String(data: data[data.startIndex..<data.startIndex + bars[3]], encoding: .utf8) else { return }
        let fields = header.split(separator: "|").map(String.init)
        guard fields.count == 4, let id = Int(fields[1]), let index = Int(fields[2]), let count = Int(fields[3]),
              count >= 1, count <= 4096, index >= 0, index < count else { return }
        let key = ObjectIdentifier(conn)
        var entry = partials[key] ?? (id, count, [:])
        if entry.id != id || entry.count != count {
            // A newer message replaces one whose parts were lost.
            if !entry.parts.isEmpty { NSLog("[MapUnderlay] dropped an incomplete message (\(entry.parts.count)/\(entry.count) parts)") }
            entry = (id, count, [:])
        }
        entry.parts[index] = data.subdata(in: data.startIndex + bars[3] + 1..<data.endIndex)
        if entry.parts.count < count { partials[key] = entry; return }
        partials.removeValue(forKey: key)
        var whole = Data()
        for i in 0..<count { whole.append(entry.parts[i]!) }
        if let s = String(data: whole, encoding: .utf8) { handle(s, from: conn) }
    }

    private func handle(_ msg: String, from conn: NWConnection) {
        let p = msg.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        switch p.first {
        case "CREATE" where p.count >= 5:
            replyConn = conn
            ensureMap(token: p[1],
                    lat: Double(p[2]) ?? 0, lng: Double(p[3]) ?? 0,
                    zoom: Double(p[4]) ?? 15)
        case "CAM" where p.count >= 6:
            mapView?.mapboxMap.setCamera(to: CameraOptions(
                    center: CLLocationCoordinate2D(latitude: Double(p[1]) ?? 0,
                            longitude: Double(p[2]) ?? 0),
                    zoom: Double(p[3]) ?? 15,
                    bearing: Double(p[4]) ?? 0,
                    pitch: Double(p[5]) ?? 0))
        case "VIS" where p.count >= 2:
            mapSceneVisible = p[1] != "0"
            applyPresentation()
        case "OCCLUDE" where p.count >= 2:
            if let color = Self.opaqueColor(p[1]) {
                occlusionColor = color
                applyPresentation()
            }
        case "LANG" where p.count >= 2:
            let locale = Locale(identifier: p[1] == "en" ? "en" : "zh-Hans")
            if locale != mapLocale {
                mapLocale = locale
                localizeMap()
            }
        case "POIS" where p.count >= 2:
            replyConn = conn
            queryCityPois(requestId: p[1])
        case "TELEM" where p.count >= 2:
            // The SDK reads this key (EventsManager) and passes it on to Mapbox Common's telemetry; it keeps the choice.
            // Sent again with LANG's repeats: only a change is written.
            let on = p[1] != "0"
            if UserDefaults.standard.object(forKey: "MGLMapboxMetricsEnabled") as? Bool != on {
                UserDefaults.standard.set(on, forKey: "MGLMapboxMetricsEnabled")
            }
        case "CITYSTYLE" where p.count >= 2:
            // Sent again with LANG's repeats: only a change is applied.
            let on = p[1] != "0"
            if on != cityStyle {
                // As Android's setCityStyle (C-145): another map page takes the map, so the dynamic farm map's hidden
                // place icons come back first and the city palette records and later restores their own visibility.
                showPlaceIcons()
                parcels?.releasePlaceIcons()
                cityStyle = on
                applyCityStyle()
            }
        case "PLACES" where p.count >= 2:
            if p[1] == "0" {
                placeIconsHidden = true
                applyPlaceIcons()
            } else {
                showPlaceIcons()
            }
        case "LOC":
            replyConn = conn
            startLocation()
        case let command? where command.hasPrefix("P") && command != "POIS" && command != "PLACES":
            replyConn = conn
            handleParcel(command, p)
        default:
            NSLog("[MapUnderlay] unknown command: \(p.first ?? "")")
        }
    }

    // MARK: - 地块层（Android GodotMapPlugin 的 setParcelSources 等；SEN-C-885）

    /// The JSON bodies may hold '|' (a nickname): everything after the fixed fields is the body.
    private func handleParcel(_ command: String, _ p: [String]) {
        func int(_ i: Int) -> Int64? { i < p.count ? Int64(p[i]) : nil }
        func body(from i: Int) -> String { i < p.count ? p[i...].joined(separator: "|") : "" }
        guard let generation = int(command == "PQUERY" ? 2 : 1) else { return }
        guard let parcels else {
            // As Android before its map exists; MapBridgeIOS holds these until READY, so only a map gone answers so.
            if command == "PSRC" || command == "PQUERY" { sendParcel("PERROR|\(generation)|0|map_not_ready") }
            return
        }
        switch command {
        case "PSRC": parcels.setSources(generation, body(from: 2))
        case "PQUERY" where p.count >= 5:
            guard let request = int(1) else { return }
            parcels.queryAt(request, generation, Double(p[3]) ?? .nan, Double(p[4]) ?? .nan)
        case "PSTATES": parcels.setStates(generation, body(from: 2))
        case "PCLAIMS": parcels.setClaims(generation, body(from: 2))
        case "PHL" where p.count >= 3: parcels.setBuildingHighlight(generation, p[2], p.count >= 4 ? p[3] : "")
        case "PZONE": parcels.setStarterZone(generation, body(from: 2))
        case "PMINI": parcels.setMiniatures(generation, body(from: 2))
        case "PCLEAR": parcels.clear(generation)
        default: NSLog("[MapUnderlay] unknown command: \(command)")
        }
    }

    /// One answer, in PARTs if it is long.
    private func sendParcel(_ s: String) {
        let data = Data(s.utf8)
        guard data.count > Self.partBytes else { send(s); return }
        partSerial += 1
        let count = (data.count + Self.partBytes - 1) / Self.partBytes
        for index in 0..<count {
            var packet = Data("PART|\(partSerial)|\(index)|\(count)|".utf8)
            packet.append(data.subdata(in: index * Self.partBytes..<min(data.count, (index + 1) * Self.partBytes)))
            replyConn?.send(content: packet, completion: .contentProcessed { _ in })
        }
    }

    /// As Android's applyMapPresentation: the map shows only while its scene does and the app is active; hidden, the
    /// window shows the scene's occlusion colour under the Godot view, and taps in flight are not answered.
    private func applyPresentation() {
        let shown = mapSceneVisible && appActive
        parcels?.setInteractive(shown)
        mapView?.isHidden = !mapSceneVisible
        if mapSceneVisible {
            applyTransparency()
        } else {
            gameWindow()?.backgroundColor = occlusionColor
        }
    }

    private static func opaqueColor(_ rgb: String) -> UIColor? {
        guard rgb.count == 7, rgb.hasPrefix("#"), let v = UInt32(rgb.dropFirst(), radix: 16) else { return nil }
        return UIColor(red: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255, blue: CGFloat(v & 0xff) / 255, alpha: 1)
    }

    // MARK: - 城市 POI（与 Android GodotMapPlugin.queryCityPois 同字段、同上限）

    private func sendPois(_ requestId: String, _ rows: [[String: Any]], error: String? = nil) {
        // Loopback UDP datagrams are small; split rows into packets of at most ~7 KB each.
        var parts: [Data] = []
        var batch: [[String: Any]] = []
        func encode(_ rows: [[String: Any]]) -> Data {
            var body: [String: Any] = ["features": rows]
            if let error { body["error"] = error }
            return (try? JSONSerialization.data(withJSONObject: body)) ?? Data("{\"features\":[]}".utf8)
        }
        for row in rows {
            if encode(batch + [row]).count > 7000, !batch.isEmpty {
                parts.append(encode(batch))
                batch = []
            }
            batch.append(row)
        }
        parts.append(encode(batch))
        for (index, part) in parts.enumerated() {
            var packet = Data("POIS|\(requestId)|\(index)|\(parts.count)|".utf8)
            packet.append(part)
            replyConn?.send(content: packet, completion: .contentProcessed { _ in })
        }
    }

    private func queryCityPois(requestId: String) {
        guard let map = mapView, styleLoaded else {
            sendPois(requestId, [], error: "loading")
            return
        }
        let english = mapLocale.identifier.hasPrefix("en")
        let options = SourceQueryOptions(sourceLayerIds: ["poi_label"], filter: true)
        _ = map.mapboxMap.querySourceFeatures(for: "composite", options: options) { [weak self, weak map] result in
            DispatchQueue.main.async {
                guard let self, let map else { return }
                switch result {
                case .failure(let error):
                    NSLog("[MapUnderlay] POI query: \(error)")
                    self.sendPois(requestId, [], error: "unavailable")
                case .success(let queried):
                    let center = map.mapboxMap.cameraState.center
                    let bounds = map.bounds
                    var points: [(CLLocationCoordinate2D, JSONObject, String?)] = []
                    for item in queried {
                        let feature = item.queriedFeature.feature
                        guard case .point(let point)? = feature.geometry, let props = feature.properties else { continue }
                        var id: String?
                        switch feature.identifier {
                        case .string(let v)?: id = v
                        case .number(let v)?: id = String(Int64(v))
                        default: id = nil
                        }
                        points.append((point.coordinates, props, id))
                    }
                    points.sort {
                        abs($0.0.latitude - center.latitude) + abs($0.0.longitude - center.longitude)
                            < abs($1.0.latitude - center.latitude) + abs($1.0.longitude - center.longitude)
                    }
                    func field(_ props: JSONObject, _ key: String) -> String {
                        switch props[key] ?? nil {
                        case .string(let v)?: return v
                        case .number(let v)?: return String(v)
                        default: return ""
                        }
                    }
                    var rows: [[String: Any]] = []
                    var seen = Set<String>()
                    for (coordinate, props, fid) in points {
                        let pixel = map.mapboxMap.point(for: coordinate)
                        if pixel.x < 0 || pixel.y < 0 || pixel.x > bounds.width || pixel.y > bounds.height { continue }
                        var name = field(props, english ? "name_en" : "name_zh-Hans")
                        if name.isEmpty { name = field(props, "name") }
                        if name.isEmpty { continue }
                        let id = "tile:" + (fid ?? "\(name):\(coordinate.longitude):\(coordinate.latitude)")
                        if !seen.insert(id).inserted { continue }
                        rows.append(["id": id, "name": name, "lat": coordinate.latitude, "lng": coordinate.longitude,
                                     "maki": field(props, "maki"), "class": field(props, "class"),
                                     "category": field(props, english ? "category_en" : "category_zh-Hans"),
                                     "rank": Double(field(props, "filterrank")) ?? 5.0])
                        if rows.count >= 100 { break }
                    }
                    self.sendPois(requestId, rows)
                }
            }
        }
    }

    private func sendReady() {
        guard styleLoaded else { return }
        let s = "READY|\(Double(UIScreen.main.scale))"
        send(s)
        NSLog("[MapUnderlay] sent \(s)")
    }

    private func send(_ s: String) {
        replyConn?.send(content: Data(s.utf8), completion: .contentProcessed { _ in })
    }

    // MARK: - 定位（Android GodotMapPlugin.startLocation 的孪生）

    /// As Android's LAST_KNOWN_MAX_AGE_MS: the game anchors on the first fix it gets, so an older cached one is never sent.
    private static let lastKnownMaxAge: TimeInterval = 5 * 60

    private func startLocation() {
        let manager: CLLocationManager
        if let m = locationManager {
            manager = m
        } else {
            manager = CLLocationManager()
            manager.desiredAccuracy = kCLLocationAccuracyBest
            manager.distanceFilter = 5 // Android's minDistance
            manager.delegate = self
            locationManager = manager
        }
        locationWanted = true
        switch manager.authorizationStatus {
        case .notDetermined:
            // iOS asks the player itself (Android: OS.request_permissions in MapBridgeAndroid); the answer comes to
            // locationManagerDidChangeAuthorization.
            manager.requestWhenInUseAuthorization()
            send("LOC|pending")
        case .authorizedWhenInUse, .authorizedAlways:
            subscribeLocation(manager)
        default:
            locationWanted = false
            send("LOC|denied")
        }
    }

    private func subscribeLocation(_ manager: CLLocationManager) {
        // On every LOC, as Android: a map scene made again gets a fresh cached fix at once, not only the next update.
        if let last = manager.location, -last.timestamp.timeIntervalSinceNow <= Self.lastKnownMaxAge {
            sendLocation(last)
        } else {
            send("LOC|pending")
        }
        // The one subscription lives as long as the app, as Android's lives as long as the plugin.
        if !locationStarted {
            locationStarted = true
            manager.startUpdatingLocation()
        }
    }

    private func sendLocation(_ location: CLLocation) {
        let c = location.coordinate
        send(String(format: "LOC|%.7f|%.7f|%.1f", c.latitude, c.longitude, max(location.horizontalAccuracy, 0)))
    }

    // MARK: - 地图

    private func ensureMap(token: String, lat: Double, lng: Double, zoom: Double) {
        guard let window = gameWindow() else { return }
        if mapView != nil {
            // 幂等重入（场景返回）：恢复可见并补发 READY
            mapSceneVisible = true
            applyPresentation()
            sendReady()
            return
        }
        MapboxOptions.accessToken = token
        let options = MapInitOptions(
                cameraOptions: CameraOptions(
                        center: CLLocationCoordinate2D(latitude: lat, longitude: lng),
                        zoom: zoom),
                styleURI: .streets)
        let mv = MapView(frame: window.bounds, mapInitOptions: options)
        mv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        // The game drives the camera every frame, so "adaptive" ornaments never hide:
        // the scale bar sat over the city title and the compass over the task button.
        // The game has its own north/zoom controls, and one credit line of its own (q(133) v3): no logo or ⓘ, which
        // under the Godot view could not be tapped anyway.
        mv.ornaments.options.scaleBar.visibility = .hidden
        mv.ornaments.options.compass.visibility = .hidden
        mv.ornaments.options.logo.visibility = .hidden
        mv.ornaments.options.attributionButton.visibility = .hidden
        window.insertSubview(mv, at: 0) // 垫底：Godot 透明视图之下
        mapView = mv
        parcels = ParcelMapController(view: mv,
                ready: { [weak self] generation, style, json in self?.sendParcel("PREADY|\(generation)|\(style)|\(json)") },
                result: { [weak self] request, generation, style, json in
                    self?.sendParcel("PRESULT|\(request)|\(generation)|\(style)|\(json)")
                },
                error: { [weak self] generation, style, code in self?.sendParcel("PERROR|\(generation)|\(style)|\(code)") })
        applyPresentation()
        mv.mapboxMap.onStyleLoaded.observe { [weak self] _ in
            NSLog("[MapUnderlay] style loaded")
            self?.styleLoaded = true
            // Streets v12 is a globe at low zoom; the game's overlay is Web Mercator, so lock it as Android does, or
            // the pins drift off the map at the country view.
            do { try self?.mapView?.mapboxMap.setProjection(StyleProjection(name: .mercator)) } catch {
                NSLog("[MapUnderlay] projection failed: \(error)")
            }
            self?.originalCityProperties.removeAll()   // a new style: its own values are read afresh
            self?.hiddenPlaces.removeAll()
            self?.localizeMap()
            self?.applyPlaceIcons()
            self?.applyCityStyle()
            self?.sendReady()
        }.store(in: &cancelables)
        mv.mapboxMap.onMapLoadingError.observe { [weak self] event in
            guard let self, !self.styleLoaded else { return }
            // Do not log request URLs or the access token carried by CREATE.
            NSLog("[MapUnderlay] map loading error type: \(event.type)")
        }.store(in: &cancelables)
        // 地图挂上后再补一次透明化（防层级变动）
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            self?.applyTransparency()
        }
        NSLog("[MapUnderlay] MapView created @(\(lat),\(lng)) z=\(zoom)")
    }

    private func localizeMap() {
        guard styleLoaded, let map = mapView?.mapboxMap else { return }
        do {
            // The parcel layers' labels are the game's own (addresses, claimers' names), as on Android.
            let base = map.allLayerIdentifiers.filter { $0.type == .symbol && !$0.id.hasPrefix("gensen-") }.map(\.id)
            try map.localizeLabels(into: mapLocale, forLayerIds: base)
        } catch {
            NSLog("[MapUnderlay] localization failed: \(error)")
        }
    }

    // MARK: - 地点图标（Android ParcelMapController.hidePlaceIcons / releasePlaceIcons 的孪生）

    private func applyPlaceIcons() {
        guard placeIconsHidden, styleLoaded, let map = mapView?.mapboxMap else { return }
        for id in Self.placeIconLayers where hiddenPlaces[id] == nil && map.layerExists(withId: id) {
            hiddenPlaces[id] = map.layerProperty(for: id, property: "visibility").value
            try? map.setLayerProperty(for: id, property: "visibility", value: "none")
        }
    }

    private func showPlaceIcons() {
        placeIconsHidden = false
        if let map = mapView?.mapboxMap, styleLoaded {
            for (id, visibility) in hiddenPlaces where map.layerExists(withId: id) {
                try? map.setLayerProperty(for: id, property: "visibility", value: visibility)
            }
        }
        hiddenPlaces.removeAll()
    }

    // MARK: - 城市配色（Android GodotMapPlugin.applyCityStyle 的孪生，颜色与字号一致）

    private func applyCityStyle() {
        guard styleLoaded, let map = mapView?.mapboxMap else { return }
        if !cityStyle {
            for o in originalCityProperties.values {
                try? map.setLayerProperty(for: o.layer, property: o.property, value: o.value)
            }
            originalCityProperties.removeAll()
            return
        }
        func set(_ id: String, _ property: String, _ value: Any) {
            let key = id + "|" + property
            if originalCityProperties[key] == nil {
                originalCityProperties[key] = (id, property, map.layerProperty(for: id, property: property).value)
            }
            do { try map.setLayerProperty(for: id, property: property, value: value) } catch {
                NSLog("[MapUnderlay] city style \(id).\(property): \(error)")
            }
        }
        // Our own layers keep their style through city palette changes (Android skips ParcelMapController.LAYERS).
        for layer in map.allLayerIdentifiers where !layer.id.hasPrefix("gensen-") {
            let id = layer.id
            let line = layer.type == .line
            if id == "land" { set(id, "background-color", "#f4f1e7") }
            else if id == "water" { set(id, "fill-color", "#a3dcea") }
            else if id == "water-shadow" { set(id, "fill-color", "#8ec4d0") }
            else if id == "waterway" { set(id, "line-color", "#a3dcea") }
            else if id == "landuse" || id == "national-park" { set(id, "fill-color", "#d4e5c8") }
            else if id == "landcover" { set(id, "fill-color", "#e1ebd8") }
            else if id == "building" { set(id, "fill-color", "#e6e1d4") }
            else if line && (id.hasPrefix("road-") || id.hasPrefix("bridge-")) && !id.contains("rail") {
                set(id, "line-color", id.hasSuffix("case") ? "#e3d8c5" : id.contains("motorway") ? "#ead2af" : "#fffdf7")
            } else if id == "poi-label" || id.contains("road-number") || id.contains("airport-label")
                        || id.contains("transit-label") || id.contains("settlement-subdivision") {
                set(id, "visibility", "none")
            } else if layer.type == .symbol {
                set(id, "text-color", "#77877c")
                set(id, "text-halo-color", "#faf8f0")
                // The country view has to tell its levels apart: country > state > the rest (city districts all 11).
                let size: Double = id.hasPrefix("country-label") || id.hasPrefix("continent-label") ? 14
                    : id.hasPrefix("state-label") ? 12 : 11
                set(id, "text-size", size)
            }
        }
    }

    // MARK: - 透明化（G3 spike 已验证逻辑）

    private func gameWindow() -> UIWindow? {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive ||
                      $0.activationState == .foregroundInactive }
            .flatMap { $0.windows }
            .filter { !$0.isHidden && $0.windowLevel == .normal && $0.rootViewController != nil }
        if let window = windows.first(where: { $0.isKeyWindow }) ?? windows.first {
            return window
        }
        // Godot's older app-delegate template can still use the legacy window.
        return UIApplication.shared.windows.first(where: {
            !$0.isHidden && $0.windowLevel == .normal && $0.rootViewController != nil
        })
    }

    private func applyTransparency() {
        guard let window = gameWindow(),
              let root = window.rootViewController?.view else { return }
        window.backgroundColor = .clear
        var stack: [UIView] = [root]
        while let v = stack.popLast() {
            v.isOpaque = false
            v.backgroundColor = .clear
            stack.append(contentsOf: v.subviews)
            var layers: [CALayer] = [v.layer]
            while let l = layers.popLast() {
                // Metal on a phone; SEN-C-884: the simulator's Godot draws with OpenGL ES (CAEAGLLayer), opaque too.
                l.isOpaque = false
                layers.append(contentsOf: l.sublayers ?? [])
            }
        }
    }
}

extension MapUnderlay: CLLocationManagerDelegate {
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard locationWanted else { return }
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            subscribeLocation(manager)
        case .denied, .restricted:
            locationWanted = false
            send("LOC|denied")
        default:
            break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if let last = locations.last { sendLocation(last) }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // No fix yet (kCLErrorLocationUnknown) keeps trying; the game falls back after its own timeout, as on Android.
        NSLog("[MapUnderlay] location error: \((error as NSError).code)")
    }
}
