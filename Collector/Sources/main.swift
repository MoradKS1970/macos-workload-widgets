import Foundation
import WorkloadKit

// WorkloadCollector: a root LaunchDaemon, started on demand by launchd when the menu bar app
// connects to its Mach service. It samples the whole machine and every process, and serves the
// result over a read-only XPC interface. It exits after a few idle minutes; launchd restarts it on
// the next connection.

setvbuf(stdout, nil, _IOLBF, 0)

let sampler = Sampler()
let service = CollectorService(sampler: sampler)
let listener = NSXPCListener(machServiceName: WorkloadConstants.collectorMachService)
listener.delegate = service
if let requirement = ClientRequirement.make() {
    // Only the menu bar app (same signing team, same bundle identifier) may connect.
    listener.setConnectionCodeSigningRequirement(requirement)
    collectorLog("client requirement: \(requirement)")
}
listener.resume()
collectorLog("WorkloadCollector \(WorkloadConstants.collectorVersion) listening on \(WorkloadConstants.collectorMachService)")

// Exit when idle so the daemon costs nothing while nobody looks at the numbers.
let idleTimer = DispatchSource.makeTimerSource(queue: .main)
idleTimer.schedule(deadline: .now() + 60, repeating: 60)
idleTimer.setEventHandler {
    if service.secondsSinceLastRequest > CollectorService.idleExitSeconds {
        collectorLog("idle for \(Int(service.secondsSinceLastRequest)) s, exiting")
        sampler.shutdown()
        exit(0)
    }
}
idleTimer.resume()

signal(SIGTERM, SIG_IGN)
let termSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
termSource.setEventHandler {
    sampler.shutdown()
    exit(0)
}
termSource.resume()

RunLoop.main.run()

func collectorLog(_ message: String) {
    print("[\(ISO8601DateFormatter().string(from: Date()))] \(message)")
}
