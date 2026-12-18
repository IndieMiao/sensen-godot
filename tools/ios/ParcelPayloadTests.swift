// SEN-C-885: ParcelPayload.swift's checks, the cases of Android's ParcelPayloadTest, ParcelLayerStateTest,
// ParcelBuildingHeightsTest and ParcelMiniaturePickTest that apply on iOS. Built and run on the Mac by
// tools/ios/test_parcel_payload.sh (swiftc, no Mapbox); prints PARCEL PAYLOAD passed/checks.
import Foundation

var checks = 0
var failures = 0
func check(_ ok: Bool, _ what: String, file: String = #file, line: Int = #line) {
    checks += 1
    if !ok { failures += 1; print("FAIL \(what) (line \(line))") }
}
func fails(_ what: String, line: Int = #line, _ body: () throws -> Void) {
    checks += 1
    do { try body(); failures += 1; print("FAIL not refused: \(what) (line \(line))") } catch {}
}
/// Canonical JSON for comparisons: keys sorted, numbers in their shortest form (JSONSerialization writes 17 digits).
func json(_ value: Any) -> String {
    switch value {
    case let text as String: return ParcelJSON.stringify(text)
    case let n as NSNumber where ParcelJSON.isBool(n): return n.boolValue ? "true" : "false"
    case let n as NSNumber:
        let d = n.doubleValue
        return d == d.rounded() && abs(d) < 1e15 ? String(Int64(d)) : "\(d)"
    case let list as [Any]: return "[" + list.map(json).joined(separator: ",") + "]"
    case let map as [String: Any]: return "{" + map.keys.sorted().map { ParcelJSON.stringify($0) + ":" + json(map[$0]!) }.joined(separator: ",") + "}"
    case is NSNull: return "null"
    default: return "?"
    }
}
func object(_ raw: String) -> [String: Any] { (try? ParcelJSON.parse(raw)) as? [String: Any] ?? [:] }

let config = #"{"parcel_url":"https://demo.example/r2/index.geojson","buildings_url":"https://demo.example/r2/buildings.geojson","min_zoom":17,"address_min_zoom":18,"promote_id":"block_id"}"#

func configs() {
    let c = try! ParcelPayload.config(config)
    check(c.parcelUrl == "https://demo.example/r2/index.geojson" && c.minZoom == 17 && c.addressMinZoom == 18, "config read")
    fails("promote_id other than block_id") { _ = try ParcelPayload.config(config.replacingOccurrences(of: "block_id", with: "parcel_id")) }
    check(!c.refetchBuildings, "refetch off by default")
    check(try! ParcelPayload.config(config.replacingOccurrences(of: "}", with: #","refetch_buildings":true}"#)).refetchBuildings, "refetch on")
    fails("refetch as a string") { _ = try ParcelPayload.config(config.replacingOccurrences(of: "}", with: #","refetch_buildings":"true"}"#)) }
    let city = try! ParcelPayload.config(config.replacingOccurrences(of: "}", with: #","city_url":"https://cdn.example/city3d/sf-r8/","city_cache_mb":120,"city_local":true}"#))
    check(city.cityUrl == "https://cdn.example/city3d/sf-r8/", "the city's address is taken as Android takes it")
    for bad in [#""city_url":"http://cdn.example/c/""#, #""city_url":"https://cdn.example/c""#, #""city_url":"https://cdn.example/c/?v=1""#,
                #""city_url":"file:///sdcard/c/""#, #""city_cache_mb":8"#, #""city_cache_mb":"200""#, #""city_local":"true""#] {
        fails(bad) { _ = try ParcelPayload.config(config.replacingOccurrences(of: "}", with: ",\(bad)}")) }
    }
    let mapbox = config.replacingOccurrences(of: #""buildings_url":"https://demo.example/r2/buildings.geojson","#, with: #""building_source":"mapbox","#)
    check((try? ParcelPayload.config(mapbox))?.buildingSource == "mapbox", "Mapbox buildings need no buildings_url")
    fails("the city needs the DataSF buildings") { _ = try ParcelPayload.config(mapbox.replacingOccurrences(of: "}", with: #","city_url":"https://cdn.example/c/"}"#)) }
    for url in ["file:///tmp/index.geojson", "http://demo.example/index.geojson", "https://name:secret@demo.example/index.geojson"] {
        fails(url) { _ = try ParcelPayload.config(config.replacingOccurrences(of: "https://demo.example/r2/index.geojson", with: url)) }
    }
    fails("address zoom under the selectable zoom") { _ = try ParcelPayload.config(config.replacingOccurrences(of: #""address_min_zoom":18"#, with: #""address_min_zoom":16"#)) }
    // The vector tiles the game sends (geo_map_config.gd): r8's tilejson.
    let vector = #"{"source_type":"vector","promote_id":"block_id","min_zoom":16,"address_min_zoom":18,"building_source":"datasf","parcel_url":"https://oss.example/r8/tilejson.json","parcel_source_layer":"parcels","source_minzoom":15,"source_maxzoom":18,"buildings_url":"https://oss.example/r8/buildings.geojson","city_url":"https://oss.example/city3d/sf-r8/","city_local":true,"city_cache_mb":200}"#
    let v = try! ParcelPayload.config(vector)
    check(v.sourceType == "vector" && v.sourceLayer == "parcels" && v.sourceMinZoom == 15 && v.sourceMaxZoom == 18, "vector source read")
    fails("vector without a layer") { _ = try ParcelPayload.config(vector.replacingOccurrences(of: #""parcel_source_layer":"parcels","#, with: "")) }
    fails("vector with both a URL and tiles") { _ = try ParcelPayload.config(vector.replacingOccurrences(of: "}", with: #","parcel_tiles":["https://oss.example/{z}/{x}/{y}.pbf"]}"#)) }
    let tiles = vector.replacingOccurrences(of: #""parcel_url":"https://oss.example/r8/tilejson.json","#, with: #""parcel_tiles":["https://oss.example/{z}/{x}/{y}.pbf"],"#)
    check((try? ParcelPayload.config(tiles))?.tiles == ["https://oss.example/{z}/{x}/{y}.pbf"], "an XYZ template")
    fails("a template without {y}") { _ = try ParcelPayload.config(tiles.replacingOccurrences(of: "{y}", with: "y")) }
}

func states() {
    let row = #"{"block_id":"p-3139010","selected":false,"claimed":true,"own":false}"#
    check(try! ParcelPayload.states("[\(row)]")[0].state.claimed, "a state row")
    fails("parcel_id") { _ = try ParcelPayload.states("[\(row.replacingOccurrences(of: "block_id", with: "parcel_id"))]") }
    fails("bare id") { _ = try ParcelPayload.states("[\(row.replacingOccurrences(of: "p-3139010", with: "3139010"))]") }
    fails("string bool") { _ = try ParcelPayload.states("[\(row.replacingOccurrences(of: #""selected":false"#, with: #""selected":"false""#))]") }
    fails("number bool") { _ = try ParcelPayload.states("[\(row.replacingOccurrences(of: #""selected":false"#, with: #""selected":0"#))]") }
    fails("twice") { _ = try ParcelPayload.states("[\(row),\(row)]") }
    fails("partial") { _ = try ParcelPayload.states(#"[{"block_id":"p-3139010","selected":true}]"#) }
    check(!(try! ParcelPayload.states("[\(row)]")[0].state.candidate), "candidate optional")
    check(try! ParcelPayload.states("[\(row.replacingOccurrences(of: "}", with: #","candidate":true}"#))]")[0].state.candidate, "candidate read")
    fails("candidate as 1") { _ = try ParcelPayload.states("[\(row.replacingOccurrences(of: "}", with: #","candidate":1}"#))]") }
}

func claims() {
    let raw = #"[{"block_id":"p-3139010","nickname":"[\"get\",\"secret\"] 小猫","center":[-122.45,37.73],"device_id":"never-export"}]"#
    let names = try! ParcelPayload.claims(raw)
    check(names.count == 1 && names[0].nickname == #"["get","secret"] 小猫"#, "the nickname as data")
    let label = ParcelPayload.claimLabel(names) as! [Any]
    check(label[0] as? String == "match" && label[2] as? String == "p-3139010" && label[3] as? String == #"["get","secret"] 小猫"#
          && label[4] as? String == "", "the nickname is a string literal in the label")
    check(!json(label).contains("never-export"), "no device identity")
    check(json(ParcelPayload.claimLabel([])) == #""""#, "no claims: an empty label")
    check(json(ParcelPayload.claimFilter([])) == #"["in",["get","block_id"],["literal",[]]]"#, "no claims: an empty filter")
    fails("empty nickname") { _ = try ParcelPayload.claims(#"[{"block_id":"p-a","nickname":""}]"#) }
    fails("bare id") { _ = try ParcelPayload.claims(#"[{"block_id":"3139010","nickname":"a"}]"#) }
    fails("twice") { _ = try ParcelPayload.claims(#"[{"block_id":"p-a","nickname":"a"},{"block_id":"p-a","nickname":"b"}]"#) }
}

func paint() {
    check(json(ParcelPayload.buildingFilter("p-3250003")) == #"["==",["get","block_id"],"p-3250003"]"#, "one parcel's highlight")
    check(json(ParcelPayload.buildingFilter("p-a\"]")) == #"["==",["get","block_id"],""]"#, "a bad id highlights nothing")
    let states: ParcelStates = [("p-own", ParcelVisualState(own: true)), ("p-taken", ParcelVisualState(claimed: true)),
                                ("p-chosen", ParcelVisualState(selected: true, claimed: true))]
    check(json(ParcelPayload.buildingColor(states)) == ##"["match",["get","block_id"],["p-own"],"#3E9B55","#D2493F"]"##, "building colour")
    check(json(ParcelPayload.buildingOpacity(states)) == #"["match",["get","block_id"],["p-own"],0.55,["p-taken"],0.5,["p-chosen"],0.7,0]"#,
          "building opacity")
    check(json(ParcelPayload.buildingOpacity([("p-own", ParcelVisualState(selected: true, own: true))])) == #"["match",["get","block_id"],["p-own"],0.75,0]"#,
          "own selected deeper")
    check(json(ParcelPayload.buildingColor([])) == ##"["match",["get","block_id"],"","#D2493F","#D2493F"]"##, "no states: still a match")
    check(json(ParcelPayload.buildingOpacity([("p-a", ParcelVisualState(selected: true))])) == #"["match",["get","block_id"],"",0,0]"#,
          "a free selection is not filled")
    check(ParcelPayload.building3dColor == "#DED7D3" && ParcelPayload.over("#FFFFFF", 0.5, "#000000") == "#808080"
          && ParcelPayload.over(ParcelPayload.ownColor, 1, ParcelPayload.building3dColor) == "#3E9B55", "colour over colour")
    check(ParcelPayload.over(ParcelPayload.takenColor, ParcelPayload.takenOpacity, ParcelPayload.building3dColor) == "#D89089", "QA293's red")
    let extruded: ParcelStates = [("p-1", ParcelVisualState(own: true)), ("p-2", ParcelVisualState(claimed: true)),
                                  ("p-3", ParcelVisualState(candidate: true)), ("p-4", ParcelVisualState(candidate: true)),
                                  ("p-5", ParcelVisualState(selected: true, claimed: true))]
    let color = ParcelPayload.extrusionColor(extruded, "p-4")
    func colorOf(_ id: String) -> String {
        for i in stride(from: 2, to: color.count - 1, by: 2) where (color[i] as? [String])?.contains(id) == true { return color[i + 1] as! String }
        return color.last as! String
    }
    let base = ParcelPayload.building3dColor
    check(colorOf("p-1") == ParcelPayload.over(ParcelPayload.ownColor, ParcelPayload.ownOpacity, base), "own in 3D")
    check(colorOf("p-3") == ParcelPayload.candidateColor, "offered house")
    check(colorOf("p-4") == ParcelPayload.over(ParcelPayload.claimableColor, 0.65, base), "picked offered house turns yellow")
    check(colorOf("p-5") == ParcelPayload.over(ParcelPayload.takenColor, ParcelPayload.takenSelectedOpacity, base), "taken selected")
    check(colorOf("p-9") == base, "plain")
    let labels = stride(from: 2, to: color.count - 1, by: 2).flatMap { color[$0] as! [String] }
    check(Set(labels).count == labels.count, "each parcel in one branch only")
    let raisedStates: ParcelStates = [("p-1", ParcelVisualState(selected: true, own: true)), ("p-2", ParcelVisualState(own: true)),
                                      ("p-3", ParcelVisualState(candidate: true))]
    check(ParcelPayload.raised(raisedStates, "") == ["p-1"] && Set(ParcelPayload.raised(raisedStates, "p-3")) == ["p-1", "p-3"]
          && ParcelPayload.raised(raisedStates, "not-an-id") == ["p-1"], "the selected parcel stands taller")
    let height = ParcelPayload.extrusionHeight(raisedStates, "p-3")
    check(height[0] as? String == "+" && json(height[1]) == #"["match",["get","block_id"],"",9,9]"#, "no matched height yet: 9 m")
    check(json(height[2]) == #"["match",["get","block_id"],["p-1","p-3"],8,0]"#, "raised 8 m")
    let heights = ParcelPayload.extrusionHeight([], "", ["p-1": 12, "p-2": 24, "p-3": 12, "bad id": 30, "p-4": .nan])
    check(json(heights[1]) == #"["match",["get","block_id"],["p-1","p-3"],12,["p-2"],24,9]"#, "heights grouped by height")
    var many: [String: Double] = [:]
    for i in 0..<3000 { many["p-\(i)"] = Double(1 + i % 120) }
    check((ParcelPayload.extrusionHeight([], "", many)[1] as! [Any]).count == 2 + 120 * 2 + 1, "3000 parcels, 120 heights: 120 branches")
    check(ParcelPayload.extrusionOpacity(0) == 0 && ParcelPayload.extrusionOpacity(0.5) == 0 && ParcelPayload.extrusionOpacity(1) == 0.1
          && ParcelPayload.extrusionOpacity(5.5) == 0.5 && ParcelPayload.extrusionOpacity(10) == 1 && ParcelPayload.extrusionOpacity(70) == 1
          && ParcelPayload.extrusionOpacity(.nan) == 0, "the buildings stand only while tilted")
    check(Set((0...700).map { ParcelPayload.extrusionOpacity(Double($0) / 10) }).count <= 11, "a pinch restyles at most 11 times")
    let ground = ParcelPayload.ambientIntensity + ParcelPayload.sunIntensity * cos(ParcelPayload.sunPolarDeg * .pi / 180)
    check(ground >= 1 && ground < 1.0005, "flat ground lit exactly 1")
    check(!ParcelPayload.heightsMoved(100, 100, 1080, 1920, 0.2) && ParcelPayload.heightsMoved(400, 400, 1080, 1920, 0)
          && ParcelPayload.heightsMoved(0, 0, 1080, 1920, -0.5) && ParcelPayload.heightsMoved(.nan, 0, 1080, 1920, 0), "heights read again")
    check(json(ParcelPayload.mapboxBuildingOpacity(16)) == #"["interpolate",["linear"],["zoom"],15,0,16,0.3]"#
          && json(ParcelPayload.mapboxBuildingOpacity(12)) == #"["interpolate",["linear"],["zoom"],15,0,15.5,0.3]"#, "Mapbox buildings fade")
}

func labels() {
    let layers = [("land", "background"), ("water-label-low", "symbol"), ("building", "fill"), ("gensen-parcel-building-base", "fill"),
                  ("road-number-shield", "symbol"), ("road-label", "symbol"), ("gensen-parcel-addresses", "symbol"), ("poi-label", "symbol")]
    let text: Set<String> = ["water-label-low", "road-label", "gensen-parcel-addresses", "poi-label"]
    check(ParcelPayload.firstBaseLabel(layers) { text.contains($0) } == "road-label", "the first base text above the buildings")
    check(ParcelPayload.firstBaseLabel(layers.filter { $0.0 != "road-label" && $0.0 != "poi-label" }) { text.contains($0) } == nil, "none")
    check(ParcelPayload.firstBaseLabel(layers.filter { $0.0 != "building" }) { text.contains($0) } == "water-label-low", "no building layer")
    let streets = [("building", "fill"), ("gensen-parcel-miniatures", "model"), ("building-entrance", "symbol"),
                   ("building-number-label", "symbol"), ("block-number-label", "symbol"), ("road-label", "symbol"), ("poi-label", "symbol")]
    let streetText: Set<String> = ["building-entrance", "building-number-label", "block-number-label", "road-label", "poi-label"]
    let fields = ["building-entrance": #"["get","ref"]"#, "building-number-label": #"["get","house_num"]"#,
                  "block-number-label": #"["get","name"]"#, "road-label": #"["get","name"]"#]
    let number = { (id: String) in ParcelPayload.numberLabel(id, fields[id]) }
    check(ParcelPayload.firstBaseLabel(streets) { streetText.contains($0) } == "building-entrance", "3D buildings stay")
    check(ParcelPayload.labelOverNumbers(streets, number) { streetText.contains($0) } == "road-label", "miniatures over the numbers")
    check(ParcelPayload.labelOverNumbers(Array(streets.dropLast(2)), number) { streetText.contains($0) } == nil, "nothing above the numbers")
}

let miniature = #"{"parcels":[{"block_id":"p-0132028","parts":[["base_2",-122.4070723,37.7990966,351.162,[2.97,1.69,1.69],0.0],"#
    + #"["cottage",-122.4071,37.7991,81.162,[0.5,0.5,0.5],0.84]]},{"block_id":"p-0131009","parts":[["base_1",-122.4077,37.7990,0.0,[1.0,1.0,1.0],0.0]]}]}"#

func miniatures() {
    let list = try! ParcelPayload.miniatures(miniature)
    check(list.map { $0.id } == ["p-0132028", "p-0131009"], "two parcels")
    let cottage = list[0].parts[1]
    check(cottage.model == "cottage" && cottage.yaw == 81.162 && cottage.scale == [0.5, 0.5, 0.5] && cottage.lift == 0.84, "the cottage")
    check((try! ParcelPayload.miniatures(#"{"parcels":[]}"#)).isEmpty, "an empty batch clears them")
    check(ParcelPayload.miniatureAsset("sheep_pen") == "gensen_mini_sheep_pen.glb" && ParcelPayload.miniatureModels.count == 7, "assets")
    for bad in [miniature.replacingOccurrences(of: "\"cottage\"", with: "\"placeholder\""),
                miniature.replacingOccurrences(of: "p-0131009", with: "p-0132028"),
                miniature.replacingOccurrences(of: "p-0131009", with: "0131009"),
                miniature.replacingOccurrences(of: "[0.5,0.5,0.5]", with: "[0.5,0.5]"),
                miniature.replacingOccurrences(of: "[0.5,0.5,0.5]", with: "[0.5,0.0,0.5]"),
                miniature.replacingOccurrences(of: "0.84]", with: "51.0]"),
                miniature.replacingOccurrences(of: "-122.4077", with: "\"-122.4077\""),
                miniature.replacingOccurrences(of: "37.7990,", with: "95.0,"),
                #"{"parcels":[{"block_id":"p-1","parts":[]}]}"#] {
        fails(bad) { _ = try ParcelPayload.miniatures(bad) }
    }
    let part = #"["coop",-122.4,37.79,0,[1,1,1],0]"#
    let tooMany = (0..<236).map { i in "{\"block_id\":\"p-\(i)\",\"parts\":[\(Array(repeating: part, count: 17).joined(separator: ","))]}" }
    fails("over 4000 parts") { _ = try ParcelPayload.miniatures("{\"parcels\":[\(tooMany.joined(separator: ","))]}") }
    let geo = ParcelPayload.miniatureGeoJson(list)
    let features = geo["features"] as! [[String: Any]]
    check(features.count == 1, "the bases are sent but not drawn")
    check(json(features[0]["geometry"]!) == #"{"coordinates":[-122.4071,37.7991],"type":"Point"}"#, "a point")
    let p = features[0]["properties"] as! [String: Any]
    check(p["block_id"] as? String == "p-0132028" && p["model"] as? String == "gensen-mini-cottage", "its model")
    check(json(p["rotation"]!) == "[0,0,81.162]" && json(p["scale"]!) == "[0.5,0.5,0.5]" && json(p["translation"]!) == "[0,0,0.84]", "its transform")
    let layer = ParcelPayload.miniatureLayer("m", "s", 16)
    let layout = layer["layout"] as! [String: Any], paint = layer["paint"] as! [String: Any]
    check(layer["type"] as? String == "model" && layout["visibility"] as? String == "none" && json(layout["model-id"]!) == #"["get","model"]"#,
          "the model layer hidden until tilted")
    check(json(paint["model-scale"]!) == #"["array","number",3,["get","scale"]]"# && paint["model-cast-shadows"] as? Bool == false, "no shadows")
    check(json(ParcelPayload.withoutMiniatures(["p-0132028", "bad id"])) == #"["!",["in",["get","block_id"],["literal",["p-0132028"]]]]"#,
          "a miniature's parcel loses its 3D building")
    check(json(ParcelPayload.withoutMiniatures([])) == #"["!",["in",["get","block_id"],["literal",[]]]]"#, "none")
}

let zone = ##"{"boundary":[[-122.409,37.800],[-122.406,37.801],[-122.405,37.798],[-122.408,37.797],[-122.409,37.800]],"line_color":"#3E7D43","line_width":3.0,"mask_color":"#FBF8F1","mask_opacity":0.45}"##

func zones() {
    check(try! ParcelPayload.starterZone("") == nil, "\"\" clears the zone")
    let marker = try! ParcelPayload.starterZone(zone)!
    check(marker.ring.count == 5 && marker.lineColor == "#3E7D43" && marker.maskOpacity == 0.45, "the zone")
    fails("open ring") { _ = try ParcelPayload.starterZone(zone.replacingOccurrences(of: "[-122.409,37.800]]", with: "[-122.409,37.801]]")) }
    fails("red") { _ = try ParcelPayload.starterZone(zone.replacingOccurrences(of: "#3E7D43", with: "red")) }
    fails("opacity 1.5") { _ = try ParcelPayload.starterZone(zone.replacingOccurrences(of: "0.45", with: "1.5")) }
    fails("no width") { _ = try ParcelPayload.starterZone(zone.replacingOccurrences(of: #""line_width":3.0,"#, with: "")) }
    fails("lat 95") { _ = try ParcelPayload.starterZone(zone.replacingOccurrences(of: "37.797", with: "95.0")) }
    fails("an array") { _ = try ParcelPayload.starterZone("[]") }
    let reversed = zone.replacingOccurrences(of: "[[-122.409,37.800],[-122.406,37.801],[-122.405,37.798],[-122.408,37.797],[-122.409,37.800]]",
                                             with: "[[-122.409,37.800],[-122.408,37.797],[-122.405,37.798],[-122.406,37.801],[-122.409,37.800]]")
    for raw in [zone, reversed] {
        let features = ParcelPayload.starterZoneGeoJson(try! ParcelPayload.starterZone(raw)!)["features"] as! [[String: Any]]
        let mask = features[0], edge = features[1]
        let rings = ((mask["geometry"] as! [String: Any])["coordinates"] as! [[[Double]]]).map { $0.map { ($0[0], $0[1]) } }
        check((mask["properties"] as! [String: Any])["kind"] as? String == "mask" && rings.count == 2, "a mask with a hole")
        check(ParcelPayload.signedArea(rings[0]) > 0 && ParcelPayload.signedArea(rings[1]) < 0, "world and hole wind oppositely")
        check((edge["geometry"] as! [String: Any])["type"] as? String == "LineString", "an edge line")
    }
}

func properties() {
    let output = ParcelPayload.publicProperties(object(#"{"block_id":"p-3139010","parcel_id":"3139010","address":null,"center":[-122,37],"geometry":{"type":"Polygon"},"device_id":"secret","other":"omit"}"#))!
    check(output["block_id"] as? String == "p-3139010" && output["parcel_id"] as? String == "3139010" && output["address"] is NSNull
          && output["center"] != nil, "public properties kept")
    check(output["geometry"] == nil && output["device_id"] == nil && output["other"] == nil, "nothing else")
    check(ParcelPayload.publicProperties(object(#"{"parcel_id":"3139010"}"#)) == nil
          && ParcelPayload.publicProperties(object(#"{"block_id":"3139010"}"#)) == nil, "bare ids never select")
    let centred = ParcelPayload.publicProperties(object(#"{"block_id":"p-1","center_lon":-122.4,"center_lat":37.8}"#))!
    check(json(centred["center"]!) == "[-122.4,37.8]", "a centre from its two numbers")
    let features = [#"{"block_id":"p-0146016","address":"625 VALLEJO ST"}"#, #"{"parcel_id":"0146017"}"#,
                    #"{"block_id":"p-0146017","parcel_id":"0146017","address":"627 VALLEJO ST","device_id":"secret"}"#].map(object)
    let found = ParcelPayload.parcelProperties("p-0146017", features)
    check(found?["address"] as? String == "627 VALLEJO ST" && found?["device_id"] == nil, "a miniature's parcel read from the source")
    check(ParcelPayload.parcelProperties("p-0146018", features) == nil && ParcelPayload.parcelProperties("p-0146017", []) == nil, "not loaded")
    let own = object(#"{"block_id":"p-0146017"}"#), other = object(#"{"block_id":"p-0146022"}"#)
    check(ParcelPayload.groundParcels([("p-0146022", other)], "p-0146017", own).map { $0.0 } == ["p-0146017"], "the building's farm alone")
    check(ParcelPayload.groundParcels([("p-0146022", other), ("p-0146017", own)], "p-0146017", nil).map { $0.0 } == ["p-0146017"], "from the fills")
    check(ParcelPayload.groundParcels([("p-0146022", other), ("p-0146017", own)], nil, nil).map { $0.0 } == ["p-0146022", "p-0146017"], "no building")
    check(ParcelPayload.groundParcels([("p-0146022", other)], "p-0146018", nil).map { $0.0 } == ["p-0146022"], "the farm in no tile")
    check(ParcelPayload.groundParcels([], "p-0146018", other).isEmpty, "the source answering another parcel")
    check(ParcelPayload.buildingParcel(own) == "p-0146017", "a building's farm")
    for bad in ["{}", #"{"block_id":17}"#, #"{"block_id":"0146017"}"#, #"{"block_id":["p-0146017"]}"#] {
        check(ParcelPayload.buildingParcel(object(bad)) == nil, "no farm: \(bad)")
    }
    check(ParcelPayload.buildingParcel(nil) == nil, "no properties")
    let answer = object(ParcelPayload.answer(["p-1"], [["block_id": "p-1"]], kind: "building", buildingSource: "datasf", buildingKey: "k", error: ""))
    check(answer["kind"] as? String == "building" && (answer["parcel_ids"] as? [String]) == ["p-1"] && answer["building_key"] as? String == "k"
          && answer["error"] as? String == "", "a query's answer")
}

func layerState() {
    func loaded() -> ParcelLayerState { let s = ParcelLayerState(); _ = s.begin(10); _ = s.loaded(s.epoch); return s }
    var state = loaded()
    var query = state.query(10)!
    state.reloading(); _ = state.loaded(state.epoch)
    check(!state.current(query) && state.query(10) != nil, "a query does not survive a style reload")
    state = loaded(); query = state.query(10)!
    _ = state.clear(10); check(!state.current(query), "nor a clear")
    _ = state.begin(11); _ = state.loaded(state.epoch)
    check(!state.current(query) && state.begin(10) == nil && !state.clear(10) && state.active, "nor a new scene")
    state = loaded()
    let first = state.query(10)!, second = state.query(10)!
    check(!state.current(first) && state.current(second), "a newer tap retires the older")
    state.invalidateQueries(); check(!state.current(second), "an invalid tap too")
    state = ParcelLayerState(); _ = state.begin(10)
    check(state.query(10) == nil, "not before the data"); _ = state.loaded(state.epoch); check(state.query(9) == nil, "not another scene")
    state = ParcelLayerState(); _ = state.begin(10)
    let visual = ParcelVisualState(selected: true, claimed: true)
    _ = try! state.update(10, [("p-a", visual)]); _ = state.loaded(state.epoch); state.reloading()
    check(!state.ready, "reloading"); _ = state.loaded(state.epoch)
    check(state.replay().map { $0.id } == ["p-a"] && state.replay()[0].state == visual, "replayed after a reload")
    state = loaded()
    let selected = ParcelVisualState(selected: true), claim = ParcelVisualState(claimed: true)
    check(try! state.update(10, [("p-a", selected), ("p-b", claim)]).count == 2, "two changed")
    check(try! state.update(10, [("p-b", claim)]).isEmpty, "unchanged")
    check(try! state.update(10, [("p-a", ParcelVisualState())]).map { $0.id } == ["p-a"], "cleared")
    check(state.replay().map { $0.id } == ["p-b"], "the others stay")
    state = loaded(); _ = try! state.update(10, [("p-a", ParcelVisualState(own: true))])
    _ = state.begin(11); _ = try! state.update(10, [("p-b", selected)]); _ = state.loaded(state.epoch)
    check(state.replay().isEmpty, "an old dataset's state cannot tint the new one")
    state = loaded(); _ = try! state.update(10, (0..<3000).map { ("p-\($0)", claim) })
    fails("over 3000 parcels") { _ = try state.update(10, [("p-new", selected)]) }
    check(state.replay().count == 3000, "no partial change")
    state = ParcelLayerState(); let oldEpoch = state.begin(10)!; _ = state.begin(11)
    check(!state.loaded(oldEpoch) && !state.ready, "an old source cannot mark the new ready")
    state = loaded(); query = state.query(10)!
    state.setInteractive(false); check(!state.current(query) && state.query(10) == nil, "hidden: no queries")
    state.setInteractive(true); check(!state.current(query) && state.query(10) != nil, "shown again: new queries only")
    final class Tap {}
    let wait = ParcelIdleWait<Tap>(), tap = Tap()
    wait.park(tap)
    check(wait.resume(false) == nil && wait.resume(true) === tap && wait.resume(true) == nil && !wait.expire(tap), "idle wait")
    let settle = ParcelQuerySettle()
    settle.reset(["p", "b"]); settle.tileLoaded("p", true); check(!settle.frameRendered(), "one source of two")
    settle.tileLoaded("b", true); check(settle.frameRendered() && settle.settled && !settle.frameRendered(), "both, one frame")
    settle.cameraChanged(); check(!settle.settled, "a camera move unsettles")
    check(ParcelQuerySettle.sourcesFor("p", datasf: true, buildings: nil).isEmpty, "no building copy: nothing settles")
    let timeout = ParcelSourceTimeout()
    let token = timeout.update(awaited: true, drawn: true)!
    check(timeout.update(awaited: true, drawn: true) == nil && timeout.fires(token), "one countdown")
    _ = timeout.update(awaited: true, drawn: false); check(!timeout.fires(token), "zoomed out: it stops")
    let source = ParcelBuildingsSource(prefix: "b")
    check(source.plan("u", exists: false) == .add, "first: add")
    let id = source.added("u")
    check(source.plan("u", exists: true) == .reuse && source.plan("v", exists: true) == .replace
          && source.plan("u", exists: true, refetch: true) == .replace, "reuse, or replace")
    check(source.markLoaded(id) && !source.markLoaded(id) && source.plan("u", exists: true, refetch: true) == .reuse, "loaded once")
    check(source.stale("b-0") && !source.stale(id) && !source.stale("x"), "stale copies")
    let selection = ParcelBuildingSelection<String>(newKey: { "k" })
    let ticket = ParcelTicket(generation: 1, epoch: 2, serial: 3)
    check(selection.remember(ticket, "g") == "k" && selection.lookup(1, 2, "k") == "g" && selection.lookup(1, 3, "k") == nil
          && selection.lookup(1, 2, "") == nil, "a volatile building key")
}

func heights() {
    let h = ParcelBuildingHeights()
    func square(_ x: Double, _ y: Double, _ d: Double) -> ParcelBuildingHeights.Shape {
        ParcelBuildingHeights.Shape([x, y, x + d, y, x + d, y + d, x, y + d, x, y])!
    }
    let footprint = ParcelBuildingHeights.Footprint(parcel: "p-1", shape: square(-122.4, 37.8, 0.0002))
    let mapbox = ParcelBuildingHeights.Building(shape: square(-122.39995, 37.80005, 0.0001), height: 12.4)
    check(h.update([mapbox], [footprint]) == ["p-1": 12], "the Mapbox building's height, in whole metres")
    check(h.update([ParcelBuildingHeights.Building(shape: mapbox.shape, height: 10)], [footprint]).isEmpty, "a lower one does not replace it")
    check(h.update([ParcelBuildingHeights.Building(shape: mapbox.shape, height: 20)], [footprint]) == ["p-1": 20], "a taller one does")
    check(h.update([ParcelBuildingHeights.Building(shape: square(-122.3, 37.8, 0.0001), height: 30)], [footprint]).isEmpty, "elsewhere: none")
    h.reset("other"); check(h.count == 0, "a new copy starts over")
    check(ParcelBuildingHeights.Shape([0, 0, 1, 1]) == nil, "not a polygon")
    // C-867's 627 Vallejo St: the green is the whole building, the lot a strip on its west side.
    let building = ParcelBuildingHeights.Shape([-122.407951, 37.798417, -122.407944, 37.79838, -122.408189, 37.798349, -122.408231, 37.798556,
                                                -122.407971, 37.798589, -122.407936, 37.798419, -122.407951, 37.798417])!
    let lot = ParcelBuildingHeights.Shape([-122.40817129611969, 37.79838930982542, -122.40820448845625, 37.798555683096254,
                                           -122.40814112126827, 37.798563630854595, -122.40810792893171, 37.79839725760165])!
    check(building.contains(-122.40808, 37.79847) && !lot.contains(-122.40808, 37.79847) && lot.contains(-122.408155, 37.79847), "on the green, off the lot")
}

func pick() {
    let lng0 = -122.4075, lat0 = 37.8, perDegree = 6378137.0 * Double.pi / 180
    func lng(_ east: Double) -> Double { lng0 + east / (perDegree * cos(lat0 * .pi / 180)) }
    func lat(_ north: Double) -> Double { lat0 + north / perDegree }
    func part(_ model: String, _ east: Double, _ north: Double, yaw: Double = 0, s: Double = 2.5, lift: Double = 0.5) -> MiniaturePart {
        MiniaturePart(model: model, lng: lng(east), lat: lat(north), yaw: yaw, scale: [s, s, s], lift: lift)
    }
    func at(_ list: [ParcelMiniature], _ ground: (Double, Double), _ camera: (Double, Double, Double), own: Set<String> = []) -> ParcelMiniaturePick.Hit? {
        ParcelMiniaturePick.pick(list, groundLng: lng(ground.0), groundLat: lat(ground.1), cameraLng: lng(camera.0), cameraLat: lat(camera.1),
                                 cameraAltitude: camera.2, own: own)
    }
    let list = [ParcelMiniature(id: "p-0131026", parts: [part("base_2", 0, 0, s: 1, lift: 0), part("cottage", 0, 0)]),
                ParcelMiniature(id: "p-behind", parts: [part("cottage", 0, 14, s: 0.5)])]
    let hit = at(list, (0, 5), (0, -300, 300))
    check(hit?.id == "p-0131026" && hit?.part.model == "cottage", "a tall cottage picks its own parcel")
    check(at(list, (0, 5), (0, 5, 400)) == nil && at(list, (0, 13), (0, -300, 300)) == nil, "past it: the ground")
    let front = [ParcelMiniature(id: "p-back", parts: [part("cottage", 0, 0)]), ParcelMiniature(id: "p-front", parts: [part("barn", 0, -10, s: 1, lift: 0)])]
    check(at(front, (0, 1), (0, -300, 100))?.id == "p-front" && at(front, (0, 1), (0, -300, 400))?.id == "p-back", "nearest the camera wins")
    let east = [ParcelMiniature(id: "p-barn", parts: [part("barn", 0, 0, yaw: 0, s: 1)])]
    let turned = [ParcelMiniature(id: "p-barn", parts: [part("barn", 0, 0, yaw: 90, s: 1)])]
    check(at(east, (5, 0), (5, 0, 300)) != nil && at(east, (0, 5), (0, 5, 300)) == nil
          && at(turned, (5, 0), (5, 0, 300)) == nil && at(turned, (0, 5), (0, 5, 300)) != nil, "boxes turn with the model")
    let ring = ParcelMiniaturePick.footprint(turned[0].parts[0])
    let norths = ring.map { ($0.1 - lat0) * perDegree }
    check(ring.count == 5 && ring.first! == ring.last! && abs(norths.max()! - 5.47) < 0.01 && abs(norths.min()! + 5.47) < 0.01, "its footprint")
    let base = [ParcelMiniature(id: "p-base", parts: [part("base_3", 0, 0, s: 2, lift: 0)])]
    check(at(base, (0, 0), (0, -300, 300)) == nil, "someone else's base picks nothing")
    check(at(base, (0, 0), (0, -300, 300), own: ["p-base"])?.id == "p-base", "one's own base does (Q-587)")
    check(ParcelMiniaturePick.pick(list, groundLng: .nan, groundLat: lat0, cameraLng: lng0, cameraLat: lat0, cameraAltitude: 300) == nil
          && ParcelMiniaturePick.pick(list, groundLng: lng0, groundLat: lat0, cameraLng: lng0, cameraLat: lat0, cameraAltitude: 0) == nil, "odd input")
}

configs(); states(); claims(); paint(); labels(); miniatures(); zones(); properties(); layerState(); heights(); pick()
print("PARCEL PAYLOAD \(checks - failures)/\(checks)")
exit(failures == 0 ? 0 : 1)
