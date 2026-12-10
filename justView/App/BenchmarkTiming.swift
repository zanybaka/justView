#if JUSTVIEW_BENCHMARK
import Foundation

enum BenchmarkTiming {
    static func recordProcessStart() {
        // Ensures LaunchTimestamp is linked early when benchmark target loads symbols.
        _ = LaunchTimestamp.processStart
    }

    static func millisecondsSinceLaunch() -> Double {
        (CFAbsoluteTimeGetCurrent() - LaunchTimestamp.processStart) * 1000
    }
}
#endif