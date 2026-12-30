import Foundation

@main struct KubeTests {
    static func main() throws {
        var passed = 0
        func check(_ condition: Bool, _ message: String) {
            guard condition else { fatalError("FAIL: \(message)") }
            passed += 1
        }
        func checkThrows(_ message: String, _ block: () throws -> Void) {
            do {
                try block()
                fatalError("FAIL (expected error): \(message)")
            } catch {
                passed += 1
            }
        }

        // 1. Target argument validation (prevent flag/path injection)
        let validTarget = KubeTarget(context: "prod-cn", namespace: "default", pod: "api-123", container: "app")
        check(try validTarget.baseArgs() == ["--context", "prod-cn", "--namespace", "default"], "Valid baseArgs")
        check(validTarget.containerArgs == ["-c", "app"], "Container args")
        checkThrows("Leading dash context") {
            _ = try KubeTarget(context: "-bad", namespace: "default", pod: "p").baseArgs()
        }
        checkThrows("Slash in pod name") {
            _ = try KubeTarget(context: "ctx", namespace: "default", pod: "a/b").baseArgs()
        }
        checkThrows("Colon in pod name") {
            _ = try KubeTarget(context: "ctx", namespace: "default", pod: "a:b").baseArgs()
        }
        checkThrows("Control char in namespace") {
            _ = try KubeTarget(context: "ctx", namespace: "ns\n", pod: "pod").baseArgs()
        }

        // 2. Container file path validation
        try KubeCLI.validateContainerPath("/tmp/report.txt")
        passed += 1
        for bad in ["tmp/a.txt", "/tmp/", "/tmp/../etc/passwd", "/tmp/./a", "/tmp/a:b", "/tmp/a\nb"] {
            checkThrows("Reject invalid container path: \(bad)") {
                try KubeCLI.validateContainerPath(bad)
            }
        }

        // 3. Shell quoting
        check(KubeCLI.shellQuote("a'b") == "'a'\\''b'", "Single quote escaping")

        // 4. Exec args & title
        let (execArgs, title) = try KubeCLI.buildExecArgs(target: validTarget)
        check(execArgs.contains("exec") && execArgs.contains("-it") && execArgs.contains("api-123"), "Exec args structure")
        check(title == "app · default/api-123", "Exec title with container")

        // 5. Pod JSON normalization & status precedence
        let sampleJSON = #"""
        {
          "items": [
            {
              "metadata": { "name": "web-1", "namespace": "prod", "creationTimestamp": "2026-12-30T00:00:00Z" },
              "spec": {
                "nodeName": "node-a",
                "containers": [{ "name": "web" }, { "name": "sidecar" }]
              },
              "status": {
                "phase": "Running",
                "containerStatuses": [
                  { "ready": true, "restartCount": 1, "state": { "running": {} } },
                  { "ready": false, "restartCount": 2, "state": { "running": {} } }
                ]
              }
            },
            {
              "metadata": { "name": "job-crash", "namespace": "prod" },
              "spec": { "containers": [{ "name": "worker" }] },
              "status": {
                "phase": "Running",
                "containerStatuses": [
                  { "ready": false, "restartCount": 5, "state": { "waiting": { "reason": "CrashLoopBackOff" } } }
                ]
              }
            },
            {
              "metadata": { "name": "dying-pod", "namespace": "prod", "deletionTimestamp": "2026-12-30T01:00:00Z" },
              "spec": { "containers": [{ "name": "app" }] },
              "status": { "phase": "Running" }
            }
          ]
        }
        """#
        let pods = try KubePod.parsePods(from: Data(sampleJSON.utf8))
        check(pods.count == 3, "Parsed 3 pods")
        check(pods[0].ready == 1 && pods[0].total == 2 && pods[0].restarts == 3, "Ready/total/restarts")
        check(pods[0].displayStatus == "NotReady" && pods[0].isAbnormal, "Running with unready container shows NotReady")
        check(pods[1].displayStatus == "CrashLoopBackOff" && pods[1].isAbnormal, "Waiting reason precedence")
        check(pods[2].displayStatus == "Terminating" && pods[2].isAbnormal, "Deletion timestamp shows Terminating")

        print("kube-tests: \(passed) checks passed")
    }
}
