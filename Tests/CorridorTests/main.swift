import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

let isolatedRoot = FileManager.default.temporaryDirectory
    .appendingPathComponent("laconiq-corridor-test-run-\(UUID().uuidString)", isDirectory: true)
try FileManager.default.createDirectory(
    at: isolatedRoot,
    withIntermediateDirectories: true,
    attributes: [.posixPermissions: 0o700]
)
_ = chmod(isolatedRoot.path, mode_t(0o700))
setenv("TMPDIR", isolatedRoot.path, 1)
// Existing tests expect an approval for every action; session approvals have their own tests.
setenv("CORRIDOR_APPROVAL_MODE", "per-action", 1)

print("Running LaconIQ Corridor automated test suite...")
let runner = TestRunner()
registerApprovalAndDigestTests(runner)
registerGovernanceAndStoreTests(runner)
registerServiceAndMockTests(runner)
registerMCPAndCLITests(runner)
registerSelfTargetAndHUDTests(runner)
registerPathJailAndDenylistTests(runner)
registerFSReadAndSearchTests(runner)
registerFSMutationConcurrencyTests(runner)
registerCommandPolicyAndScrubTests(runner)
registerProcessSupervisorPTYTests(runner)
registerScreenAndClipboardSecurityTests(runner)
registerV13ZeroConfigAndRemediationTests(runner)
registerFinalDocsTests(runner)
registerPackagingRound2Tests(runner)
registerSmallIssuesTests(runner)
registerAppConfigureTests(runner)
registerAppConfigureRound2Tests(runner)
registerLocalDashboardOnlyTests(runner)
registerFolderAccessTests(runner)
registerSessionApprovalTests(runner)

let allPassed = runner.printSummary()
try? FileManager.default.removeItem(at: isolatedRoot)
exit(allPassed ? 0 : 1)
