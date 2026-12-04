#if os(Windows)
import XCTest
import CZenzBackend

final class GpuDeviceMatchingTests: XCTestCase {
    private func withCStringArray<Result>(_ strings: [String], _ body: (UnsafePointer<UnsafePointer<CChar>?>?) -> Result) -> Result {
        func visit(_ index: Int, _ pointers: [UnsafePointer<CChar>?]) -> Result {
            if index == strings.count {
                return pointers.withUnsafeBufferPointer { body($0.baseAddress) }
            }
            return strings[index].withCString { visit(index + 1, pointers + [$0]) }
        }
        return visit(0, [])
    }

    private func selectedIndex(isGPU: [Bool], names: [String], descriptions: [String], query: String?) -> Int {
        precondition(isGPU.count == names.count && names.count == descriptions.count)
        return isGPU.withUnsafeBufferPointer { flags in
            withCStringArray(names) { namePointers in
                withCStringArray(descriptions) { descriptionPointers in
                    if let query {
                        return query.withCString {
                            azk_windows_select_gpu_device_index(flags.count, flags.baseAddress, namePointers, descriptionPointers, $0)
                        }
                    }
                    return azk_windows_select_gpu_device_index(flags.count, flags.baseAddress, namePointers, descriptionPointers, nil)
                }
            }
        }
    }

    func testSelectsNonFirstGPUByNameOrDescription() {
        let isGPU = [false, true, true]
        let names = ["CPU", "Vulkan0", "Vulkan1"]
        let descriptions = ["CPU", "NVIDIA GeForce GTX 1660", "AMD Radeon RX 7600"]
        XCTAssertEqual(selectedIndex(isGPU: isGPU, names: names, descriptions: descriptions, query: "radeon"), 2)
        XCTAssertEqual(selectedIndex(isGPU: isGPU, names: names, descriptions: descriptions, query: "Vulkan1"), 2)
    }

    func testSkipsMatchingNonGPU() {
        XCTAssertEqual(selectedIndex(isGPU: [false, true], names: ["CPU", "Vulkan0"],
                                     descriptions: ["Radeon CPU", "AMD Radeon RX 7600"], query: "radeon"), 1)
        XCTAssertEqual(selectedIndex(isGPU: [false, true], names: ["CPU", "Vulkan0"],
                                     descriptions: ["Radeon CPU", "NVIDIA GeForce GTX 1660"], query: "radeon"), -1)
    }

    func testFirstMatchingGPUWins() {
        XCTAssertEqual(selectedIndex(isGPU: [false, true, true], names: ["CPU", "Vulkan0", "Vulkan1"],
                                     descriptions: ["CPU", "AMD Radeon RX 7600", "AMD Radeon RX 7900"], query: "radeon"), 1)
    }

    func testSelectionRejectsMissingOrEmptyQueryAndNoMatch() {
        let queries: [String?] = ["missing", "", nil]
        for query in queries {
            XCTAssertEqual(selectedIndex(isGPU: [true], names: ["Vulkan0"], descriptions: ["GPU"], query: query), -1)
        }
        XCTAssertEqual(selectedIndex(isGPU: [], names: [], descriptions: [], query: "GPU"), -1)
        XCTAssertEqual(azk_windows_select_gpu_device_index(1, nil, nil, nil, "GPU"), -1)
    }

    func testNameAndDescriptionSubstringsIgnoreCase() {
        XCTAssertTrue(azk_windows_gpu_device_matches("Vulkan0", "vUlKaN0"))
        XCTAssertTrue(azk_windows_gpu_device_matches("Vulkan1", "KAN1"))
        XCTAssertTrue(azk_windows_gpu_device_matches("NVIDIA GeForce RTX 5060 Ti", "rtx 5060"))
        XCTAssertTrue(azk_windows_gpu_device_matches("NVIDIA GeForce RTX 5060 Ti", "TI"))
        XCTAssertTrue(azk_windows_gpu_device_matches("GPU Ä", "ä"))
    }

    func testNonmatchesAndEmptyStrings() {
        XCTAssertFalse(azk_windows_gpu_device_matches("Vulkan0", "Vulkan1"))
        XCTAssertFalse(azk_windows_gpu_device_matches("Vulkan0", "Vulkan00"))
        XCTAssertFalse(azk_windows_gpu_device_matches("", "GPU"))
        XCTAssertFalse(azk_windows_gpu_device_matches("Vulkan0", " Vulkan0"))
        XCTAssertTrue(azk_windows_gpu_device_matches("Vulkan0", ""))
        XCTAssertFalse(azk_windows_gpu_device_matches(nil, "GPU"))
        XCTAssertFalse(azk_windows_gpu_device_matches("Vulkan0", nil))
    }
}
#endif
