import AppKit

/// Eager-init so TTFP is measured from process start, not first `draw`.
private let _ttfpAnchor: CFAbsoluteTime = LaunchTimestamp.processStart

#if JUSTVIEW_BENCHMARK
BenchmarkTiming.recordProcessStart()
#endif

// App launch runs on the main thread; isolate AppDelegate creation for @MainActor types.
let appDelegate: AppDelegate = MainActor.assumeIsolated {
    AppDelegate()
}
NSApplication.shared.delegate = appDelegate
_ = NSApplicationMain(CommandLine.argc, CommandLine.unsafeArgv)