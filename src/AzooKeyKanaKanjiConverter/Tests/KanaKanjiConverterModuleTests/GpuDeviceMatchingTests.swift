#if os(Windows)
import XCTest
import CZenzBackend

final class GpuDeviceMatchingTests: XCTestCase {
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
