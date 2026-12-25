import Darwin
import Foundation

/// Measures the memory used by an app together with its helper processes.
public enum ProcessMemory {
    private typealias ResponsiblePID = @convention(c) (pid_t) -> pid_t

    /// WebKit's page processes are started by launchd, so parent pids alone would miss them. macOS
    /// tracks which app each one works for; this looks that up and falls back to parents if absent.
    private static let responsiblePID: ResponsiblePID? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid") else {
            return nil
        }
        return unsafeBitCast(symbol, to: ResponsiblePID.self)
    }()

    /// Returns total bytes for each root pid, using the same figure Activity Monitor shows as "Memory".
    public static func footprints(of roots: Set<pid_t>) -> [pid_t: Int64] {
        guard !roots.isEmpty else { return [:] }
        var totals: [pid_t: Int64] = [:]
        for pid in allPIDs() {
            guard let root = owner(of: pid, among: roots) else { continue }
            totals[root, default: 0] += footprint(of: pid)
        }
        return totals
    }

    public static func footprint(of pid: pid_t) -> Int64 {
        var info = rusage_info_v4()
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }
        return status == 0 ? Int64(info.ri_phys_footprint) : 0
    }

    private static func owner(of pid: pid_t, among roots: Set<pid_t>) -> pid_t? {
        var current = pid
        for _ in 0..<12 where current > 1 {
            if roots.contains(current) { return current }
            current = parent(of: current)
        }
        if let responsible = responsiblePID?(pid), roots.contains(responsible) { return responsible }
        return nil
    }

    private static func parent(of pid: pid_t) -> pid_t {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.stride)
        return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size ? pid_t(info.pbi_ppid) : 0
    }

    private static func allPIDs() -> [pid_t] {
        let capacity = Int(proc_listallpids(nil, 0)) + 64
        var pids = [pid_t](repeating: 0, count: capacity)
        let count = proc_listallpids(&pids, Int32(capacity * MemoryLayout<pid_t>.stride))
        return pids.prefix(max(0, Int(count))).filter { $0 > 0 }
    }
}
