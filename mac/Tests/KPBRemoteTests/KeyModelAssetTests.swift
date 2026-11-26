import Foundation
import XCTest
@testable import KPBRemote

final class KeyModelAssetTests: XCTestCase {
    func testAssetContainsPickerFinishesAndKeepsEveryKeyAddressable() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let asset = try Data(contentsOf: root.appendingPathComponent("assets/kpb/KPB_Pocket_Block.glb"),
                             options: .mappedIfSafe)
        let bytes = asset.dropFirst(12).prefix(4)
        let jsonLength = bytes.enumerated().reduce(0) { $0 | (Int($1.element) << ($1.offset * 8)) }
        let document = try XCTUnwrap(JSONSerialization.jsonObject(with: asset.dropFirst(20).prefix(jsonLength))
            as? [String: Any])
        let variantExtension = "KHR_materials_variants"
        let extensions = try XCTUnwrap(document["extensions"] as? [String: [String: Any]])
        let variants = try XCTUnwrap(extensions[variantExtension]?["variants"] as? [[String: String]])
        XCTAssertEqual(Set(variants.compactMap { $0["name"] }), Set(KeyModelFinish.allCases.map(\.rawValue)))

        let nodes = try XCTUnwrap(document["nodes"] as? [[String: Any]])
        let ids = nodes.compactMap { ($0["extras"] as? [String: Any])?["wire_id"] as? UInt8 }
        XCTAssertEqual(ids.sorted(), KPBKey.allCases.map(\.rawValue).sorted())

        let meshes = try XCTUnwrap(document["meshes"] as? [[String: Any]])
        func node(named name: String) throws -> [String: Any] {
            try XCTUnwrap(nodes.first { $0["name"] as? String == name }, name)
        }

        func primitives(named name: String) throws -> [[String: Any]] {
            let mesh = meshes[try XCTUnwrap(node(named: name)["mesh"] as? Int)]
            return try XCTUnwrap(mesh["primitives"] as? [[String: Any]], name)
        }

        let shoulders: [KPBKey] = [.l1, .l2, .r1, .r2]
        let capNames = shoulders.map { "\($0.title) sculpted shoulder cap" }
        let frontLegends = ["select", "equal", "start"]
        for name in ["Lower front fascia", "Rear shell · tapered display housing and raised grip",
                     "A convex cap", "D-pad single-piece cross keycap", "SELECT keycap", "Satin amber power keycap"]
            + capNames + frontLegends.map({ "\($0) molded panel label" }) {
            for primitive in try primitives(named: name) {
                let extensions = try XCTUnwrap(primitive["extensions"] as? [String: [String: Any]], name)
                let mappings = try XCTUnwrap(extensions[variantExtension]?["mappings"] as? [[String: Any]], name)
                XCTAssertEqual(mappings.flatMap { $0["variants"] as? [Int] ?? [] }.sorted(), Array(variants.indices), name)
                XCTAssertEqual(Set(mappings.compactMap { $0["material"] as? Int }).count, variants.count, name)
            }
        }

        for name in frontLegends {
            let legend = try node(named: "\(name) molded panel label")
            let position = try XCTUnwrap(legend["translation"] as? [Double])
            let key = try node(named: "KEY_\(name.uppercased())")
            let keyPosition = try XCTUnwrap(key["translation"] as? [Double])
            XCTAssertEqual(position[0], keyPosition[0], accuracy: 0.00001, name)
            XCTAssertLessThan(position[1], keyPosition[1], name)
        }

        for (key, capName) in zip(shoulders, capNames) {
            let group = try node(named: "KEY_\(key.title)")
            let extras = try XCTUnwrap(group["extras"] as? [String: Any])
            XCTAssertEqual(extras["wire_id"] as? UInt8, key.rawValue)
            let travel = try XCTUnwrap(extras["press_travel_mm"] as? Double)
            XCTAssertGreaterThan(travel, 0, key.title)
            let children = try XCTUnwrap(group["children"] as? [Int])
            let names = children.compactMap { nodes[$0]["name"] as? String }
            XCTAssertTrue(names.contains(capName), key.title)
            XCTAssertTrue(names.contains("\(key.title) shoulder marking"), key.title)
            let cap = try node(named: capName)
            XCTAssertEqual((cap["extras"] as? [String: Any])?["selection_surface"] as? Bool, true, capName)
        }

        let accessors = try XCTUnwrap(document["accessors"] as? [[String: Any]])
        for (name, width, otherAxis, otherLength) in [
            ("Perforated top acoustic grille", 0.07425, 2, 0.0043),
            ("Flush upper-rear perforated insert", 0.0409, 1, 0.0276),
            ("Satin amber power keycap", 0.0010, 1, 0.0044)
        ] {
            let primitive = try XCTUnwrap(primitives(named: name).first, name)
            let attributes = try XCTUnwrap(primitive["attributes"] as? [String: Int], name)
            let accessor = accessors[try XCTUnwrap(attributes["POSITION"])]
            let minimum = try XCTUnwrap(accessor["min"] as? [Double], name)
            let maximum = try XCTUnwrap(accessor["max"] as? [Double], name)
            let scale = try node(named: name)["scale"] as? [Double] ?? [1, 1, 1]
            XCTAssertEqual((maximum[0] - minimum[0]) * scale[0], width, accuracy: 0.0001, name)
            XCTAssertEqual((maximum[otherAxis] - minimum[otherAxis]) * scale[otherAxis], otherLength, accuracy: 0.0001, name)
            if name == "Flush upper-rear perforated insert" {
                XCTAssertLessThan((minimum[0] + maximum[0]) / 2, 0, "Vent belongs on the right when viewed from the back")
            }
        }

        let materials = try XCTUnwrap(document["materials"] as? [[String: Any]])
        for finish in KeyModelFinish.allCases {
            let name = "\(finish.rawValue) · Lower fascia"
            let material = try XCTUnwrap(materials.first { $0["name"] as? String == name }, name)
            let extensions = material["extensions"] as? [String: [String: Double]]
            let transmission = extensions?["KHR_materials_transmission"]?["transmissionFactor"] ?? 0
            if finish == .atomsWhite {
                XCTAssertTrue((0.22...0.46).contains(transmission), name)
            } else {
                XCTAssertEqual(transmission, 0, name)
            }
            let legendName = "\(finish.rawValue) · Lower fascia legends"
            let legend = try XCTUnwrap(materials.first { $0["name"] as? String == legendName }, legendName)
            let color = (legend["pbrMetallicRoughness"] as? [String: Any])?["baseColorFactor"] as? [Double]
            XCTAssertEqual(color?.last ?? 1, 1, legendName)
        }
    }
}
